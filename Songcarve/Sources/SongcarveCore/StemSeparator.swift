import Foundation
import AVFoundation
import CoreMedia
import CoreML

// MARK: - Models

/// The four AI-separated instrument groups (Spleeter 4-stem).
public enum Stem: String, CaseIterable, Codable, Sendable, Identifiable {
    case vocals
    case drums
    case bass
    case other

    public var id: String { rawValue }

    public var icon: String {
        switch self {
        case .vocals: return "mic.fill"
        case .drums: return "drum.fill"
        case .bass: return "guitars.fill"
        case .other: return "pianokeys"
        }
    }

    /// Localization key for the display name.
    public var titleKey: String {
        switch self {
        case .vocals: return "Voces"
        case .drums: return "Batería"
        case .bass: return "Bajo"
        case .other: return "Otros"
        }
    }
}

/// Persistent description of a song's separated stems (stored in the library JSON).
public struct StemSet: Codable, Hashable, Sendable {
    /// Stem raw value → file name inside the song's stems folder.
    public var files: [String: String]
    public var createdAt: Date
    public var duration: Double
    public var model: String

    public init(files: [String: String], createdAt: Date = Date(), duration: Double, model: String = StemSeparator.modelName) {
        self.files = files
        self.createdAt = createdAt
        self.duration = duration
        self.model = model
    }

    public func fileName(for stem: Stem) -> String? { files[stem.rawValue] }
    public var stemCount: Int { files.count }
}

public enum StemSeparationError: LocalizedError {
    case modelMissing
    case noAudio
    case cancelled
    case failed(String)

    public var errorDescription: String? {
        switch self {
        case .modelMissing:
            return L10n.t("No se encontró el modelo de separación de pistas (Spleeter4Model.mlmodelc).")
        case .noAudio:
            return L10n.t("El archivo no contiene audio que se pueda separar.")
        case .cancelled:
            return L10n.t("Separación cancelada.")
        case .failed(let m):
            return L10n.t("No se pudieron separar las pistas: %@", m)
        }
    }
}

// MARK: - Separator (Spleeter 4-stem on Core ML)

/// On-device AI stem separation (vocals, drums, bass, other) using Deezer's Spleeter 4-stem model converted to Core ML.
/// Portions of this implementation come from swift-spleeter by Kiichi Ito (MIT License) — see ThirdPartyNotices.
public enum StemSeparator {

    public static let modelName = "Spleeter 4-stem · Core ML"
    private static let lock = NSLock()
    private static var cachedSeparator: SpleeterSeparator?

    /// Finds the bundled compiled Core ML model. Override with SONGCARVE_SPLEETER_MODEL for CLI/development.
    public static func modelURL() -> URL? {
        if let env = ProcessInfo.processInfo.environment["SONGCARVE_SPLEETER_MODEL"], !env.isEmpty {
            let url = URL(fileURLWithPath: env)
            if FileManager.default.fileExists(atPath: url.path) { return url }
        }
        if let url = Bundle.main.url(forResource: "Spleeter4Model", withExtension: "mlmodelc") {
            return url
        }
        let exeDir = Bundle.main.bundleURL.deletingLastPathComponent()
        for candidate in [exeDir.appendingPathComponent("Spleeter4Model.mlmodelc"),
                          exeDir.appendingPathComponent("Resources/Spleeter4Model.mlmodelc")] {
            if FileManager.default.fileExists(atPath: candidate.path) { return candidate }
        }
        return nil
    }

    public static var isAvailable: Bool { modelURL() != nil }

    private static func separator(modelURL: URL) throws -> SpleeterSeparator {
        lock.lock()
        defer { lock.unlock() }
        if let cached = cachedSeparator { return cached }
        let config = MLModelConfiguration()
        config.computeUnits = .cpuOnly
        let model: MLModel
        do {
            model = try MLModel(contentsOf: modelURL, configuration: config)
        } catch {
            throw StemSeparationError.failed(error.localizedDescription)
        }
        let inference = CoreMLMaskInference(model: model, maskNames: SpleeterStemLayout.four.maskNames)
        let separator = SpleeterSeparator(stems: .four, inference: inference,
                                          configuration: SpleeterConfiguration(framesPerWindow: 512),
                                          fft: try AccelerateRealFFT(size: 4096))
        cachedSeparator = separator
        return separator
    }

    /// Separates `url` into four stems written as AAC (.m4a, 44.1 kHz stereo) files inside `outputDirectory`.
    /// - Parameters:
    ///   - progress: fraction (0...1) and a status line.
    ///   - isCancelled: polled between model windows; throw `StemSeparationError.cancelled` when true.
    @discardableResult
    public static func separate(url: URL, outputDirectory: URL,
                                progress: ((Double, String) -> Void)? = nil,
                                isCancelled: () -> Bool = { false }) throws -> [Stem: URL] {
        guard let modelURL = modelURL() else { throw StemSeparationError.modelMissing }
        progress?(0.01, L10n.t("Cargando modelo de IA…"))
        let separator = try separator(modelURL: modelURL)
        if isCancelled() { throw StemSeparationError.cancelled }

        progress?(0.03, L10n.t("Leyendo audio…"))
        let audio = try decodeStereo44k(url: url)
        let total = audio.left.count
        guard total > 0 else { throw StemSeparationError.noAudio }
        let window = separator.windowLength
        let windowCount = (total + window - 1) / window

        let fm = FileManager.default
        try fm.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
        let order: [Stem] = [.vocals, .drums, .bass, .other]
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: 44100.0,
            AVNumberOfChannelsKey: 2,
            AVEncoderBitRateKey: 192_000,
            AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue,
        ]
        var writers: [AVAudioFile] = []
        do {
            for stem in order {
                let outURL = outputDirectory.appendingPathComponent("\(stem.rawValue).m4a")
                try? fm.removeItem(at: outURL)
                let writer = try AVAudioFile(forWriting: outURL, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
                writers.append(writer)
            }
        } catch {
            throw StemSeparationError.failed(error.localizedDescription)
        }
        let writeFormat = writers[0].processingFormat
        guard let pcm = AVAudioPCMBuffer(pcmFormat: writeFormat, frameCapacity: AVAudioFrameCount(window)) else {
            throw StemSeparationError.failed(T("No se pudo reservar el búfer de audio."))
        }
        var left = [Float](repeating: 0, count: window)
        var right = [Float](repeating: 0, count: window)

        for w in 0..<windowCount {
            if isCancelled() { throw StemSeparationError.cancelled }
            let start = w * window
            let end = min(total, start + window)
            let real = end - start
            for i in 0..<window {
                if start + i < end {
                    left[i] = audio.left[start + i]
                    right[i] = audio.right[start + i]
                } else {
                    left[i] = 0
                    right[i] = 0
                }
            }
            let stems: [[[Float]]]
            do {
                stems = try separator.separate([left, right])
            } catch {
                throw StemSeparationError.failed(error.localizedDescription)
            }
            for (idx, _) in order.enumerated() {
                guard idx < stems.count, let chL = stems[idx].first, let chR = stems[idx].count > 1 ? stems[idx][1] : stems[idx].first else { continue }
                pcm.frameLength = AVAudioFrameCount(real)
                guard let dstL = pcm.floatChannelData?[0], let dstR = pcm.floatChannelData?[1] else { continue }
                for i in 0..<real {
                    dstL[i] = chL[i]
                    dstR[i] = chR[i]
                }
                do {
                    try writers[idx].write(from: pcm)
                } catch {
                    throw StemSeparationError.failed(error.localizedDescription)
                }
            }
            if isCancelled() { throw StemSeparationError.cancelled }
            let fraction = Double(w + 1) / Double(windowCount)
            progress?(0.04 + 0.94 * fraction, L10n.t("Separando pistas con IA… (%d de %d)", w + 1, windowCount))
        }
        // Close the AAC files before returning.
        writers.removeAll()
        var result: [Stem: URL] = [:]
        for stem in order {
            result[stem] = outputDirectory.appendingPathComponent("\(stem.rawValue).m4a")
        }
        progress?(1.0, L10n.t("Pistas listas"))
        return result
    }

    // MARK: Stereo decoding at 44.1 kHz (the model's sample rate)

    public static func decodeStereo44k(url: URL) throws -> (left: [Float], right: [Float], sampleRate: Double) {
        let asset = AVURLAsset(url: url)
        guard let track = asset.tracks(withMediaType: .audio).first else { throw StemSeparationError.noAudio }
        let reader: AVAssetReader
        do { reader = try AVAssetReader(asset: asset) } catch { throw StemSeparationError.failed(error.localizedDescription) }
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: 44100.0,
            AVNumberOfChannelsKey: 2,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
        ]
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: settings)
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { throw StemSeparationError.failed(T("El formato de audio no es compatible.")) }
        reader.add(output)
        guard reader.startReading() else { throw StemSeparationError.failed(reader.error?.localizedDescription ?? T("Error de lectura")) }

        var interleaved: [Float] = []
        while reader.status == .reading {
            guard let sampleBuffer = output.copyNextSampleBuffer() else { break }
            defer { CMSampleBufferInvalidate(sampleBuffer) }
            guard let blockBuffer = CMSampleBufferGetDataBuffer(sampleBuffer) else { continue }
            var length = 0
            var dataPointer: UnsafeMutablePointer<Int8>?
            let status = CMBlockBufferGetDataPointer(blockBuffer, atOffset: 0, lengthAtOffsetOut: nil,
                                                     totalLengthOut: &length, dataPointerOut: &dataPointer)
            guard status == kCMBlockBufferNoErr, let pointer = dataPointer, length > 0 else { continue }
            let count = length / MemoryLayout<Float>.size
            pointer.withMemoryRebound(to: Float.self, capacity: count) { floatPtr in
                interleaved.append(contentsOf: UnsafeBufferPointer(start: floatPtr, count: count))
            }
        }
        if reader.status == .failed { throw StemSeparationError.failed(reader.error?.localizedDescription ?? T("Error de lectura")) }
        let frames = interleaved.count / 2
        var left = [Float](repeating: 0, count: frames)
        var right = [Float](repeating: 0, count: frames)
        interleaved.withUnsafeBufferPointer { bp in
            guard let base = bp.baseAddress else { return }
            for i in 0..<frames {
                left[i] = base[2 * i]
                right[i] = base[2 * i + 1]
            }
        }
        return (left, right, 44100.0)
    }
}
