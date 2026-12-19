import Foundation
import AVFoundation
import CoreMedia

public enum SongcarveError: LocalizedError {
    case noAudioTrack
    case decodeFailed(String)
    case emptyAudio
    case unsupportedFormat(String)
    case toolMissing(String)
    case downloadFailed(String)
    case analysisFailed(String)

    public var errorDescription: String? {
        switch self {
        case .noAudioTrack: return T("El archivo no contiene una pista de audio.")
        case .decodeFailed(let m): return TF("No se pudo leer el audio: %@", m)
        case .emptyAudio: return T("El audio está vacío.")
        case .unsupportedFormat(let m): return m
        case .toolMissing(let m): return m
        case .downloadFailed(let m): return m
        case .analysisFailed(let m): return m
        }
    }
}

public struct DecodedAudio: Sendable {
    public let samples: [Float]
    public let sampleRate: Double
    public var duration: Double { Double(samples.count) / sampleRate }
}

/// Decodes any AVFoundation-readable audio file into mono Float32 PCM at 22.05 kHz.
public enum AudioDecoder {

    public static let analysisSampleRate: Double = 22050

    public static func decode(url: URL, sampleRate: Double = analysisSampleRate,
                              progress: ((Double) -> Void)? = nil) throws -> DecodedAudio {
        let asset = AVURLAsset(url: url)
        let tracks = asset.tracks(withMediaType: .audio)
        guard let track = tracks.first else {
            throw SongcarveError.noAudioTrack
        }
        let durationSeconds = CMTimeGetSeconds(asset.duration)
        let totalSeconds = durationSeconds.isFinite && durationSeconds > 0 ? durationSeconds : 0

        let reader: AVAssetReader
        do {
            reader = try AVAssetReader(asset: asset)
        } catch {
            throw SongcarveError.decodeFailed(error.localizedDescription)
        }

        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: NSNumber(value: sampleRate),
            AVNumberOfChannelsKey: NSNumber(value: 1),
            AVLinearPCMBitDepthKey: NSNumber(value: 32),
            AVLinearPCMIsFloatKey: NSNumber(value: true),
            AVLinearPCMIsBigEndianKey: NSNumber(value: false),
            AVLinearPCMIsNonInterleaved: NSNumber(value: false),
        ]

        let output = AVAssetReaderTrackOutput(track: track, outputSettings: settings)
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else {
            throw SongcarveError.decodeFailed(T("El formato de audio no es compatible."))
        }
        reader.add(output)
        guard reader.startReading() else {
            throw SongcarveError.decodeFailed(reader.error?.localizedDescription ?? T("Error desconocido"))
        }

        var samples: [Float] = []
        let expected = totalSeconds > 0 ? Int(totalSeconds * sampleRate) : 0
        if expected > 0 { samples.reserveCapacity(expected) }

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
                samples.append(contentsOf: UnsafeBufferPointer(start: floatPtr, count: count))
            }
            if let progress, expected > 0 {
                progress(min(1.0, Double(samples.count) / Double(expected)))
            }
        }

        if reader.status == .failed {
            throw SongcarveError.decodeFailed(reader.error?.localizedDescription ?? T("Error de lectura"))
        }
        guard !samples.isEmpty else { throw SongcarveError.emptyAudio }

        // Guard against NaN/Inf samples.
        for i in 0..<samples.count where !samples[i].isFinite {
            samples[i] = 0
        }
        progress?(1.0)
        return DecodedAudio(samples: samples, sampleRate: sampleRate)
    }

    /// Quick check that AVFoundation can open the file for playback.
    public static func canOpenForPlayback(url: URL) -> Bool {
        do {
            _ = try AVAudioFile(forReading: url)
            return true
        } catch {
            return false
        }
    }
}
