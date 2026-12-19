import Foundation
import Accelerate

/// Local chord / tempo / key recognition engine.
/// Pipeline: PCM → high-resolution STFT chroma + short-window onset envelope → tempo & DP beat tracking
/// → beat-synchronous chroma → Viterbi chord decoding → key detection.
public enum ChordAnalyzer {

    public typealias ProgressHandler = (_ fraction: Double, _ stage: String) -> Void

    // MARK: - Public API

    public static func analyze(url: URL, progress: ProgressHandler? = nil) throws -> Analysis {
        progress?(0.01, L10n.t("Leyendo audio…"))
        let decoded = try AudioDecoder.decode(url: url) { p in
            progress?(0.01 + 0.14 * p, L10n.t("Leyendo audio…"))
        }
        return analyze(samples: decoded.samples, sampleRate: decoded.sampleRate) { p, stage in
            progress?(0.15 + 0.85 * p, stage)
        }
    }

    public static func analyze(samples: [Float], sampleRate: Double, duration: Double? = nil,
                               progress: ProgressHandler? = nil) -> Analysis {
        let params = Params()
        let debug = ProcessInfo.processInfo.environment["SONGCARVE_DEBUG"] != nil
        let sr = sampleRate
        let n = samples.count
        let audioDuration = duration ?? (Double(n) / sr)
        guard n > 0 else { return fallbackAnalysis(duration: audioDuration) }

        progress?(0.0, L10n.t("Analizando espectro…"))

        // =====================================================================
        // MARK: 1. High-resolution STFT for chroma
        // =====================================================================
        let cW = params.chromaWindow          // 4096
        let cN = params.chromaFFT             // 16384
        let cHop = params.chromaHop           // 512
        let cHalf = cN / 2
        let cLog2n = vDSP_Length(log2(Double(cN)))
        let cBinHz = sr / Double(cN)
        let cMaxBin = min(cHalf - 1, Int(params.maxFreq / cBinHz))
        let cBins = cMaxBin + 1
        let cFrames = max(1, (n - 1) / cHop + 1)
        let cHalfWindowSec = Double(cW) / 2.0

        guard let cSetup = vDSP_create_fftsetup(cLog2n, FFTRadix(kFFTRadix2)) else {
            return fallbackAnalysis(duration: audioDuration)
        }
        defer { vDSP_destroy_fftsetup(cSetup) }

        var cWindow = [Float](repeating: 0, count: cW)
        vDSP_hann_window(&cWindow, vDSP_Length(cW), Int32(vDSP_HANN_DENORM))

        let cRealp = UnsafeMutablePointer<Float>.allocate(capacity: cHalf)
        let cImagp = UnsafeMutablePointer<Float>.allocate(capacity: cHalf)
        cRealp.initialize(repeating: 0, count: cHalf)
        cImagp.initialize(repeating: 0, count: cHalf)
        let mags = UnsafeMutablePointer<Float>.allocate(capacity: cFrames * cBins)
        mags.initialize(repeating: 0, count: cFrames * cBins)
        var rms = [Float](repeating: 0, count: cFrames)
        defer {
            cRealp.deinitialize(count: cHalf); cRealp.deallocate()
            cImagp.deinitialize(count: cHalf); cImagp.deallocate()
            mags.deinitialize(count: cFrames * cBins); mags.deallocate()
        }

        // With vDSP_fft_zrip: |X| = 2·DFT. For a sine of amplitude A, DFT peak = A·sum(w)/2, so |X| = A·sum(w).
        let cMagNorm = 1.0 / cWindow.reduce(0, +)

        var tmpC = [Float](repeating: 0, count: cW)
        let cHalfCount = cW / 2

        for f in 0..<cFrames {
            let base = f * cHop
            let avail = max(0, min(cW, n - base))
            vDSP_vclr(&tmpC, 1, vDSP_Length(cW))
            if avail > 0 {
                samples.withUnsafeBufferPointer { sp in
                    _ = memcpy(&tmpC, sp.baseAddress! + base, avail * MemoryLayout<Float>.size)
                }
            }
            var frameRMS: Float = 0
            vDSP_rmsqv(tmpC, 1, &frameRMS, vDSP_Length(cW))
            rms[f] = frameRMS
            vDSP_vmul(tmpC, 1, cWindow, 1, &tmpC, 1, vDSP_Length(cW))

            tmpC.withUnsafeBufferPointer { bp in
                for i in 0..<cHalfCount {
                    cRealp[i] = bp[2 * i]
                    cImagp[i] = bp[2 * i + 1]
                }
            }
            for i in cHalfCount..<cHalf {
                cRealp[i] = 0
                cImagp[i] = 0
            }
            var split = DSPSplitComplex(realp: cRealp, imagp: cImagp)
            vDSP_fft_zrip(cSetup, &split, 1, cLog2n, FFTDirection(FFT_FORWARD))

            let row = f * cBins
            mags[row] = 0
            for k in 1...cMaxBin {
                let re = cRealp[k], im = cImagp[k]
                mags[row + k] = sqrt(re * re + im * im) * cMagNorm
            }
            if f % 1024 == 0 {
                progress?(0.04 + 0.42 * Double(f) / Double(cFrames), L10n.t("Analizando espectro…"))
            }
        }

        // =====================================================================
        // MARK: 2. Tuning estimation
        // =====================================================================
        var tuningOffset = 0.0
        do {
            var hist = [Double](repeating: 0, count: 20)
            let bLow = max(2, Int(110.0 / cBinHz))
            let bHigh = min(cMaxBin - 1, Int(1800.0 / cBinHz))
            if bHigh > bLow {
                var f = 0
                while f < cFrames {
                    let row = f * cBins
                    for k in bLow...bHigh {
                        let m = mags[row + k]
                        if m > 0.01 && m > mags[row + k - 1] && m >= mags[row + k + 1] {
                            let freq = Double(k) * cBinHz
                            let midi = 69.0 + 12.0 * log2(freq / 440.0)
                            let dev = (midi - midi.rounded()) * 100.0
                            if abs(dev) <= 50 {
                                let idx = max(0, min(19, Int((dev + 50.0) / 5.0)))
                                hist[idx] += Double(m)
                            }
                        }
                    }
                    f += 2
                }
                let total = hist.reduce(0, +)
                if total > 0 {
                    var bestIdx = 0
                    var bestVal = -1.0
                    for i in 0..<20 {
                        let v = hist[i] + 0.6 * hist[(i + 19) % 20] + 0.6 * hist[(i + 1) % 20]
                        if v > bestVal { bestVal = v; bestIdx = i }
                    }
                    let centerCents = -50.0 + (Double(bestIdx) + 0.5) * 5.0
                    tuningOffset = max(-0.45, min(0.45, centerCents / 100.0))
                }
            }
        }
        if debug { debugLog("tuningOffset=\(tuningOffset)\n") }

        // =====================================================================
        // MARK: 3. Chroma filterbank & per-frame chroma
        // =====================================================================
        struct NoteBand {
            let pc: Int
            let isBass: Bool
            let weight: Float
            let bins: [(Int, Float)]
        }
        var bands: [NoteBand] = []
        for midi in 36...96 {
            let f = 440.0 * pow(2.0, (Double(midi - 69) + tuningOffset) / 12.0)
            if f < 45 || f > params.maxFreq - 30 { continue }
            let halfSemi = f * (pow(2.0, 0.5 / 12.0) - 1.0)
            let lo = f - halfSemi
            let hi = f + halfSemi
            var b0 = Int(floor(lo / cBinHz))
            var b1 = Int(ceil(hi / cBinHz))
            b0 = max(1, b0)
            b1 = min(cMaxBin, b1)
            guard b0 <= b1 else { continue }
            var weights: [(Int, Float)] = []
            var wsum: Float = 0
            for b in b0...b1 {
                // Raised-cosine profile centred on the note frequency, reaching zero at ±half a semitone.
                let x = abs(Double(b) * cBinHz - f) / halfSemi
                let w = Float(0.5 * (1.0 + cos(.pi * min(1.0, x))))
                if w > 0.01 { weights.append((b, w)); wsum += w }
            }
            guard wsum > 0 else { continue }
            for i in 0..<weights.count { weights[i].1 /= wsum }
            // Octave weighting: fundamentals in the mid register carry the harmony;
            // very low bass (harmonics-rich) and very high notes count less in the full chroma.
            let w: Float
            switch midi {
            case ..<48: w = 0.6
            case 48..<60: w = 1.0
            case 60..<72: w = 1.0
            case 72..<84: w = 0.78
            default: w = 0.55
            }
            bands.append(NoteBand(pc: midi % 12, isBass: midi <= params.bassMaxMidi, weight: w, bins: weights))
        }

        let frameChroma = UnsafeMutablePointer<Float>.allocate(capacity: cFrames * 12)
        let frameBass = UnsafeMutablePointer<Float>.allocate(capacity: cFrames * 12)
        frameChroma.initialize(repeating: 0, count: cFrames * 12)
        frameBass.initialize(repeating: 0, count: cFrames * 12)
        defer {
            frameChroma.deinitialize(count: cFrames * 12); frameChroma.deallocate()
            frameBass.deinitialize(count: cFrames * 12); frameBass.deallocate()
        }

        for f in 0..<cFrames {
            let row = f * cBins
            var full = [Float](repeating: 0, count: 12)
            var bass = [Float](repeating: 0, count: 12)
            for band in bands {
                var e: Float = 0
                for (b, w) in band.bins { e += w * mags[row + b] }
                e *= band.weight
                full[band.pc] += e
                if band.isBass { bass[band.pc] += e }
            }
            let out = f * 12
            for p in 0..<12 { frameChroma[out + p] = full[p]; frameBass[out + p] = bass[p] }
            if f % 1024 == 0 {
                progress?(0.47 + 0.1 * Double(f) / Double(cFrames), L10n.t("Extrayendo armonía…"))
            }
        }

        // =====================================================================
        // MARK: 4. Short-window STFT for the onset envelope (precise timing)
        // =====================================================================
        let oW = params.onsetWindow          // 1024
        let oN = params.onsetFFT             // 2048
        let oHop = params.onsetHop           // 256
        let oHalf = oN / 2
        let oLog2n = vDSP_Length(log2(Double(oN)))
        let oFPS = sr / Double(oHop)
        let oBinHz = sr / Double(oN)
        let oMaxBin = min(oHalf - 1, Int(params.onsetMaxFreq / oBinHz))
        let lowBin = max(1, Int(params.lowBandHz / oBinHz))
        let oFrames = max(1, (n - 1) / oHop + 1)

        var flux = [Float](repeating: 0, count: oFrames)
        var lowFlux = [Float](repeating: 0, count: oFrames)
        if let oSetup = vDSP_create_fftsetup(oLog2n, FFTRadix(kFFTRadix2)) {
            defer { vDSP_destroy_fftsetup(oSetup) }
            var oWindow = [Float](repeating: 0, count: oW)
            vDSP_hann_window(&oWindow, vDSP_Length(oW), Int32(vDSP_HANN_DENORM))
            let oRealp = UnsafeMutablePointer<Float>.allocate(capacity: oHalf)
            let oImagp = UnsafeMutablePointer<Float>.allocate(capacity: oHalf)
            oRealp.initialize(repeating: 0, count: oHalf)
            oImagp.initialize(repeating: 0, count: oHalf)
            defer {
                oRealp.deinitialize(count: oHalf); oRealp.deallocate()
                oImagp.deinitialize(count: oHalf); oImagp.deallocate()
            }
            let oHalfCount = oW / 2
            let oNorm = 2.0 / Float(oW)
            let fluxGain = params.fluxLogGain
            var prevLog = [Float](repeating: 0, count: oMaxBin + 1)
            var curLog = [Float](repeating: 0, count: oMaxBin + 1)
            var tmpO = [Float](repeating: 0, count: oW)
            for f in 0..<oFrames {
                let base = f * oHop
                let avail = max(0, min(oW, n - base))
                vDSP_vclr(&tmpO, 1, vDSP_Length(oW))
                if avail > 0 {
                    samples.withUnsafeBufferPointer { sp in
                        _ = memcpy(&tmpO, sp.baseAddress! + base, avail * MemoryLayout<Float>.size)
                    }
                }
                vDSP_vmul(tmpO, 1, oWindow, 1, &tmpO, 1, vDSP_Length(oW))
                tmpO.withUnsafeBufferPointer { bp in
                    for i in 0..<oHalfCount {
                        oRealp[i] = bp[2 * i]
                        oImagp[i] = bp[2 * i + 1]
                    }
                }
                for i in oHalfCount..<oHalf { oRealp[i] = 0; oImagp[i] = 0 }
                var split = DSPSplitComplex(realp: oRealp, imagp: oImagp)
                vDSP_fft_zrip(oSetup, &split, 1, oLog2n, FFTDirection(FFT_FORWARD))
                var fluxSum: Float = 0
                var lowSum: Float = 0
                for k in 1...oMaxBin {
                    let re = oRealp[k], im = oImagp[k]
                    let m = sqrt(re * re + im * im) * oNorm
                    let l = log1p(m * fluxGain)
                    curLog[k] = l
                    if f > 0 {
                        let d = l - prevLog[k]
                        if d > 0 {
                            fluxSum += d
                            if k <= lowBin { lowSum += d }
                        }
                    }
                }
                flux[f] = fluxSum
                lowFlux[f] = lowSum
                swap(&prevLog, &curLog)
                if f % 2048 == 0 {
                    progress?(0.57 + 0.05 * Double(f) / Double(oFrames), L10n.t("Detectando ataques…"))
                }
            }
        }

        // Normalize onset envelope: remove local mean (±0.2 s), half-wave rectify, scale to unit std.
        let halfWin = max(2, Int(round(0.2 * oFPS)))
        var pref = [Double](repeating: 0, count: oFrames + 1)
        for t in 0..<oFrames { pref[t + 1] = pref[t] + Double(flux[t]) }
        var oenv = [Float](repeating: 0, count: oFrames)
        for t in 0..<oFrames {
            let lo = max(0, t - halfWin), hi = min(oFrames - 1, t + halfWin)
            let mean = (pref[hi + 1] - pref[lo]) / Double(hi - lo + 1)
            oenv[t] = Float(max(0, Double(flux[t]) - mean))
        }
        var variance: Float = 0
        for v in oenv { variance += v * v }
        let oStd = sqrt(variance / Float(max(1, oFrames))) + 1e-6
        for t in 0..<oFrames { oenv[t] /= oStd }

        var lowMax: Float = 0
        for v in lowFlux { if v > lowMax { lowMax = v } }
        let lowOnset: [Float] = lowMax > 0 ? lowFlux.map { $0 / lowMax } : lowFlux

        progress?(0.64, L10n.t("Detectando pulso…"))

        // =====================================================================
        // MARK: 5. Tempo estimation (autocorrelation + prior)
        // =====================================================================
        let lagMin = max(4, Int(floor(oFPS * 60.0 / params.maxBPM)))
        let lagMax = max(lagMin + 2, Int(ceil(oFPS * 60.0 / params.minBPM)))
        let acCount = min(oFrames, lagMax * 2 + 2) + 1
        var ac = [Float](repeating: 0, count: max(1, acCount))
        let acMax = ac.count - 1
        if acMax >= lagMin {
            for lag in lagMin...min(lagMax, acMax) {
                var sum: Float = 0
                let count = oFrames - lag
                if count > 0 {
                    for t in 0..<count { sum += oenv[t] * oenv[t + lag] }
                    ac[lag] = sum / Float(count)
                }
            }
        }
        var bestLag = lagMin
        var bestScore = -Float.greatestFiniteMagnitude
        if acMax >= lagMin {
            for lag in lagMin...min(lagMax, acMax) {
                let bpm = 60.0 * oFPS / Double(lag)
                let w = exp(-0.5 * pow(log2(bpm / params.tempoCenter) / params.tempoSigma, 2.0))
                let score = Double(ac[lag]) * w
                if score > Double(bestScore) { bestScore = Float(score); bestLag = lag }
            }
        }
        // Metrical-level check: ballads are often tracked at double time (e.g. 136–148 BPM).
        // If the two-beat periodicity is comparably strong, step down to the slower pulse.
        var centerLag = bestLag
        var halvedTempo = false
        let bestBPM = 60.0 * oFPS / Double(bestLag)
        if bestBPM > 126.0 && bestBPM / 2.0 >= 58.0 {
            let doubledLag = bestLag * 2
            if doubledLag + 1 <= acMax {
                var peakLag = doubledLag
                var peakVal = Double(ac[doubledLag])
                for d in max(lagMin, doubledLag - 2)...min(acMax, doubledLag + 2) {
                    if Double(ac[d]) > peakVal { peakVal = Double(ac[d]); peakLag = d }
                }
                let fastVal = Double(ac[bestLag])
                if fastVal > 0 && peakVal >= 0.68 * fastVal {
                    centerLag = peakLag
                    halvedTempo = true
                }
            }
        }
        var refinedLag = Double(centerLag)
        if centerLag - 1 >= 1 && centerLag + 1 <= acMax {
            let a = Double(ac[centerLag - 1]), b = Double(ac[centerLag]), c = Double(ac[centerLag + 1])
            let denom = a - 2 * b + c
            if abs(denom) > 1e-12 {
                let delta = max(-0.5, min(0.5, 0.5 * (a - c) / denom))
                refinedLag = Double(centerLag) + delta
            }
        }
        let oPeriod = max(Double(lagMin), refinedLag) // onset frames per beat
        let tempoEstimate = 60.0 * oFPS / oPeriod
        var periodSec = oPeriod / oFPS
        if debug {
            if centerLag * 2 <= acMax {
                debugLog(String(format: "tempoLevel fast=%.1f acFast=%.4f acDouble=%.4f halved=%@\n", bestBPM, Double(ac[bestLag]), Double(ac[centerLag * 2 <= acMax ? centerLag * 2 : 0]), halvedTempo ? "yes" : "no"))
            } else {
                debugLog(String(format: "tempoLevel fast=%.1f acFast=%.4f halved=%@\n", bestBPM, Double(ac[bestLag]), halvedTempo ? "yes" : "no"))
            }
        }
        if debug {
            var cands: [(Double, Double)] = []
            if acMax >= lagMin {
                for lag in lagMin...min(lagMax, acMax) {
                    let bpm = 60.0 * oFPS / Double(lag)
                    let w = exp(-0.5 * pow(log2(bpm / params.tempoCenter) / params.tempoSigma, 2.0))
                    cands.append((bpm, Double(ac[lag]) * w))
                }
            }
            let top = cands.sorted { $0.1 > $1.1 }.prefix(5).map { String(format: "%.1f:%.4f", $0.0, $0.1) }.joined(separator: " ")
            debugLog("tempoEstimate=\(tempoEstimate) period=\(oPeriod) top=[\(top)]\n")
        }
        if periodSec <= 0.12 || periodSec >= 2.5 { periodSec = 0.5 }

        // =====================================================================
        // MARK: 6. DP beat tracking (Ellis 2007) on the onset envelope
        // =====================================================================
        let score = UnsafeMutablePointer<Float>.allocate(capacity: oFrames)
        let backlink = UnsafeMutablePointer<Int32>.allocate(capacity: oFrames)
        score.initialize(repeating: 0, count: oFrames)
        backlink.initialize(repeating: -1, count: oFrames)
        defer {
            score.deinitialize(count: oFrames); score.deallocate()
            backlink.deinitialize(count: oFrames); backlink.deallocate()
        }
        let tauMin = max(1, Int(oPeriod * (halvedTempo ? 0.72 : 0.5)))
        let tauMax = max(tauMin + 1, Int(oPeriod * (halvedTempo ? 1.4 : 2.0)))
        let tightness = params.tightness
        let logPeriod = log(Float(oPeriod))
        for t in 0..<oFrames {
            var best: Float = 0
            var bestPrev: Int32 = -1
            let lo = max(0, t - tauMax)
            let hi = t - tauMin
            if hi >= lo {
                for pIdx in lo...hi {
                    let prev = score[pIdx]
                    if prev <= -1e20 { continue }
                    let lag = Float(t - pIdx)
                    let cand = prev - tightness * pow(log(lag) - logPeriod, 2.0)
                    if cand > best { best = cand; bestPrev = Int32(pIdx) }
                }
            }
            score[t] = oenv[t] + best
            backlink[t] = bestPrev
        }
        var endFrame = oFrames - 1
        var bestEnd = -Float.greatestFiniteMagnitude
        let endSearchLo = max(0, oFrames - 1 - Int(oPeriod * 1.5))
        for t in endSearchLo..<oFrames {
            let remaining = Float(max(1, oFrames - t))
            let pen = 0.25 * tightness * pow(log(remaining) - logPeriod, 2.0)
            let v = score[t] - pen
            if v > bestEnd { bestEnd = v; endFrame = t }
        }
        var beatFrames: [Int] = []
        var cursor = endFrame
        while cursor >= 0 {
            beatFrames.append(cursor)
            let prev = Int(backlink[cursor])
            if prev < 0 || prev >= cursor { break }
            cursor = prev
        }
        beatFrames.reverse()
        let onsetLatencySamples = params.onsetLatencySamples // calibrated window offset
        var rawBeats: [Double] = beatFrames.map { f in
            (Double(f) * Double(oHop) + Double(onsetLatencySamples)) / sr
        }
        rawBeats = rawBeats.filter { $0 > -0.05 && $0 < audioDuration + 0.05 }

        var bpm = tempoEstimate
        if rawBeats.count >= 4 {
            let diffs = zip(rawBeats.dropFirst(), rawBeats).map { $0 - $1 }
            let sorted = diffs.sorted()
            let median = sorted[sorted.count / 2]
            if median.isFinite && median > 0.15 && median < 2.5 {
                periodSec = median
                bpm = 60.0 / median
            }
        } else {
            rawBeats = []
            var t = 0.0
            while t < audioDuration + periodSec { rawBeats.append(t); t += periodSec }
        }
        bpm = max(40.0, min(220.0, bpm))
        if debug {
            let s = rawBeats.map { String(format: "%.2f", $0) }.joined(separator: ",")
            debugLog("rawBeats(\(rawBeats.count))=[\(s)]\n")
        }

        // =====================================================================
        // MARK: 7. Beat-synchronous aggregation
        // =====================================================================
        func aggregate(t0: Double, t1: Double) -> (full: [Float], bass: [Float], energy: Float, valid: Bool) {
            var full = [Float](repeating: 0, count: 12)
            var bass = [Float](repeating: 0, count: 12)
            if t0 >= audioDuration - 0.04 || t1 <= t0 + 1e-4 {
                return (full, bass, 0, false)
            }
            let t1c = min(t1, audioDuration)
            // Frames whose window centre lies in [t0, t1c).
            var f0 = Int(ceil((t0 * sr - cHalfWindowSec) / Double(cHop)))
            var f1 = Int(ceil((t1c * sr - cHalfWindowSec) / Double(cHop))) - 1
            if f1 < f0 {
                let fc = Int(round(((t0 + t1c) * 0.5 * sr - cHalfWindowSec) / Double(cHop)))
                f0 = fc; f1 = fc
            }
            f0 = max(0, min(cFrames - 1, f0))
            f1 = max(f0, min(cFrames - 1, f1))
            var energySum: Float = 0
            let count = f1 - f0 + 1
            for f in f0...f1 {
                let row = f * 12
                for p in 0..<12 {
                    full[p] += frameChroma[row + p]
                    bass[p] += frameBass[row + p]
                }
                energySum += rms[f]
            }
            return (full, bass, energySum / Float(count), true)
        }
        func l2normalize(_ v: inout [Float]) {
            var s: Float = 0
            for x in v { s += x * x }
            let nrm = sqrt(s)
            if nrm > 1e-12 { for i in 0..<v.count { v[i] /= nrm } }
        }

        // =====================================================================
        // MARK: 8. Downbeat selection (chord-change novelty + low-band onsets)
        // =====================================================================
        var downbeatOffset = 0
        if rawBeats.count >= 8 {
            let rCount = rawBeats.count
            var rawFull = [[Float]](repeating: [Float](repeating: 0, count: 12), count: rCount)
            var rawBass = [[Float]](repeating: [Float](repeating: 0, count: 12), count: rCount)
            for i in 0..<rCount {
                let t0 = rawBeats[i]
                let t1 = i + 1 < rCount ? rawBeats[i + 1] : t0 + periodSec
                var agg = aggregate(t0: t0, t1: t1)
                l2normalize(&agg.full)
                l2normalize(&agg.bass)
                rawFull[i] = agg.full
                rawBass[i] = agg.bass
            }
            var novelty = [Float](repeating: 0, count: rCount)
            var novMax: Float = 0
            for i in 1..<rCount {
                var dFull: Float = 0, dBass: Float = 0
                for p in 0..<12 {
                    let a = rawFull[i][p] - rawFull[i - 1][p]
                    let b = rawBass[i][p] - rawBass[i - 1][p]
                    dFull += a * a; dBass += b * b
                }
                novelty[i] = 0.45 * sqrt(dFull) + 0.55 * sqrt(dBass)
                if novelty[i] > novMax { novMax = novelty[i] }
            }
            if novMax > 0 { for i in 0..<rCount { novelty[i] /= novMax } }
            var bestOffset = 0
            var bestScore: Float = -1
            for d in 0..<4 {
                var s: Float = 0
                var i = d
                while i < rCount {
                    let frame = min(oFrames - 1, max(0, Int(round((rawBeats[i] * sr - Double(onsetLatencySamples)) / Double(oHop)))))
                    var lo: Float = 0
                    for k in max(0, frame - 2)...min(oFrames - 1, frame + 3) { lo = max(lo, lowOnset[k]) }
                    s += 0.62 * novelty[i] + 0.38 * lo
                    i += 4
                }
                if s > bestScore { bestScore = s; bestOffset = d }
            }
            downbeatOffset = bestOffset
            if debug { debugLog("downbeatOffset=\(downbeatOffset)\n") }
        }

        // =====================================================================
        // MARK: 9. Bar-aligned beat grid (4/4)
        // =====================================================================
        var grid: [Double]
        if rawBeats.isEmpty {
            grid = []
        } else {
            grid = Array(rawBeats[min(downbeatOffset, rawBeats.count - 1)...])
        }
        // Prepend whole bars while the extrapolated start stays within ~3.5 beats of 0.
        while true {
            let candidate = (grid.first ?? 0) - 4.0 * periodSec
            if candidate < -3.5 * periodSec { break }
            grid.insert(contentsOf: [candidate, candidate + periodSec, candidate + 2 * periodSec, candidate + 3 * periodSec], at: 0)
        }
        var guardCount = 0
        while guardCount < 100_000 {
            let countOK = grid.count % 4 == 0 && !grid.isEmpty
            let last = grid.last ?? 0
            if countOK && last >= audioDuration - 0.12 { break }
            if grid.isEmpty { grid = [0, periodSec, 2 * periodSec, 3 * periodSec]; continue }
            grid.append(last + periodSec)
            guardCount += 1
        }
        if grid.count < 4 {
            grid = [0, periodSec, 2 * periodSec, 3 * periodSec]
        }

        progress?(0.72, L10n.t("Reconociendo acordes…"))

        // =====================================================================
        // MARK: 10. Chord states & templates
        // =====================================================================
        let qualityWeights: [ChordQuality: [Float]] = [
            .major: [1.0, 0.8, 0.9],
            .minor: [1.0, 0.8, 0.9],
            .dominant7: [1.0, 0.75, 0.75, 0.9],
            .minor7: [1.0, 0.75, 0.75, 0.9],
            .major7: [1.0, 0.75, 0.75, 0.85],
            .sus4: [1.0, 0.9, 0.9],
            .sus2: [1.0, 0.9, 0.9],
            .diminished: [1.0, 0.9, 0.9],
            .power: [1.0, 1.0],
        ]
        let qualityPrior: [ChordQuality: Float] = [
            .major: 0.025, .minor: 0.035, .dominant7: -0.015, .minor7: -0.03, .major7: -0.085,
            .sus4: -0.075, .sus2: -0.085, .diminished: -0.09, .power: -0.16,
        ]
        let templateQualities: [ChordQuality] = [.major, .minor, .dominant7, .minor7, .major7, .sus4, .sus2, .diminished, .power]
        struct State {
            let chord: ChordSymbol
            let template: [Float]
            let root: Int?
            let prior: Float
        }
        var states: [State] = []
        for q in templateQualities {
            let weights = qualityWeights[q] ?? [1, 0.8, 0.9]
            let intervals = q.intervals
            for r in 0..<12 {
                var t = [Float](repeating: 0, count: 12)
                for (idx, iv) in intervals.enumerated() {
                    t[(r + iv) % 12] = weights[min(idx, weights.count - 1)]
                }
                var s: Float = 0
                for x in t { s += x * x }
                let nrm = sqrt(s)
                for i in 0..<12 { t[i] /= nrm }
                states.append(State(chord: ChordSymbol(root: r, quality: q), template: t, root: r, prior: qualityPrior[q] ?? 0))
            }
        }
        let noneIndex = states.count
        let stateCount = states.count + 1

        let beatCount = grid.count
        var beatChroma = [[Float]](repeating: [Float](repeating: 0, count: 12), count: beatCount)
        var beatBass = [[Float]](repeating: [Float](repeating: 0, count: 12), count: beatCount)
        var beatEnergy = [Float](repeating: 0, count: beatCount)
        var beatValid = [Bool](repeating: false, count: beatCount)
        var beatDuration = [Float](repeating: 0.5, count: beatCount)
        for i in 0..<beatCount {
            let t0 = grid[i]
            let t1 = i + 1 < beatCount ? grid[i + 1] : grid[i] + periodSec
            beatDuration[i] = Float(max(0.05, t1 - t0))
            var agg = aggregate(t0: t0, t1: t1)
            l2normalize(&agg.full)
            l2normalize(&agg.bass)
            beatChroma[i] = agg.full
            beatBass[i] = agg.bass
            beatEnergy[i] = agg.energy
            beatValid[i] = agg.valid
        }

        // =====================================================================
        // MARK: 11. Emissions & Viterbi decoding
        // =====================================================================
        let emissionScale = params.emissionScale
        let stayBonus = params.stayBonus
        var emit = [Float](repeating: 0, count: beatCount * stateCount)
        for t in 0..<beatCount {
            let c = beatChroma[t]
            let b = beatBass[t]
            let silent = !beatValid[t] || beatEnergy[t] < params.silenceRMS || grid[t] >= audioDuration - 0.05
            for s in 0..<states.count {
                let st = states[s]
                var dot: Float = 0
                for p in 0..<12 { dot += c[p] * st.template[p] }
                var sc = dot + (st.root != nil ? params.bassRootWeight * b[st.root!] : 0) + st.prior
                if silent { sc -= 0.5 }
                emit[t * stateCount + s] = sc * emissionScale
            }
            emit[t * stateCount + noneIndex] = (silent ? 3.0 : params.noneScore) * emissionScale
        }

        let dp = UnsafeMutablePointer<Float>.allocate(capacity: stateCount)
        var dpNew = [Float](repeating: 0, count: stateCount)
        let back = UnsafeMutablePointer<Int16>.allocate(capacity: beatCount * stateCount)
        dp.initialize(repeating: 0, count: stateCount)
        back.initialize(repeating: 0, count: beatCount * stateCount)
        defer {
            dp.deinitialize(count: stateCount); dp.deallocate()
            back.deinitialize(count: beatCount * stateCount); back.deallocate()
        }
        for s in 0..<stateCount { dp[s] = emit[s] }
        if beatCount > 1 {
            for t in 1..<beatCount {
                var bestVal = -Float.greatestFiniteMagnitude
                var bestIdx = 0
                var secondVal = -Float.greatestFiniteMagnitude
                for s in 0..<stateCount {
                    let v = dp[s]
                    if v > bestVal { secondVal = bestVal; bestVal = v; bestIdx = s }
                    else if v > secondVal { secondVal = v }
                }
                let row = t * stateCount
                for s in 0..<stateCount {
                    let stay = dp[s] + stayBonus
                    let other = s == bestIdx ? secondVal : bestVal
                    if stay >= other {
                        dpNew[s] = emit[row + s] + stay
                        back[row + s] = Int16(s)
                    } else {
                        dpNew[s] = emit[row + s] + other
                        back[row + s] = Int16(bestIdx)
                    }
                }
                for s in 0..<stateCount { dp[s] = dpNew[s] }
                if t % 128 == 0 {
                    progress?(0.72 + 0.16 * Double(t) / Double(beatCount), L10n.t("Reconociendo acordes…"))
                }
            }
        }
        var bestLast = 0
        var bestLastVal = -Float.greatestFiniteMagnitude
        for s in 0..<stateCount { if dp[s] > bestLastVal { bestLastVal = dp[s]; bestLast = s } }
        var labelIdx = [Int](repeating: noneIndex, count: beatCount)
        var cur = bestLast
        var ti = beatCount - 1
        while ti >= 0 {
            labelIdx[ti] = cur
            if ti == 0 { break }
            cur = Int(back[ti * stateCount + cur])
            ti -= 1
        }
        var chords: [String] = []
        chords.reserveCapacity(beatCount)
        for t in 0..<beatCount {
            let s = labelIdx[t]
            chords.append(s == noneIndex ? "N.C." : states[s].chord.canonical)
        }

        if debug {
            let nShow = min(beatCount, 96)
            var lines: [String] = []
            for t in 0..<nShow {
                var scores: [(String, Float)] = []
                for s in 0..<states.count {
                    let st = states[s]
                    var dot: Float = 0
                    for p in 0..<12 { dot += beatChroma[t][p] * st.template[p] }
                    scores.append((st.chord.canonical, dot + (st.root != nil ? params.bassRootWeight * beatBass[t][st.root!] : 0) + st.prior))
                }
                scores.sort { $0.1 > $1.1 }
                let top = scores.prefix(4).map { "\($0.0):\(String(format: "%.2f", $0.1))" }.joined(separator: " ")
                let chromaText = beatChroma[t].map { String(format: "%.2f", $0) }.joined(separator: ",")
                lines.append(String(format: "  beat %2d t=%.2f dur=%.2f rms=%.4f -> %@ | %@ | c=[%@]", t, grid[t], beatDuration[t], beatEnergy[t], chords[t], top, chromaText))
            }
            debugLog(lines.joined(separator: "\n") + "\n")
        }

        // =====================================================================
        // MARK: 12. Key detection (chroma profile + diatonic chord fit)
        // =====================================================================
        var globalChroma = [Float](repeating: 0, count: 12)
        for t in 0..<beatCount where beatValid[t] {
            let w = beatDuration[t]
            for p in 0..<12 { globalChroma[p] += beatChroma[t][p] * w }
        }
        let key = detectKey(chroma: globalChroma, chords: chords, durations: beatDuration)
        progress?(0.94, L10n.t("Generando partitura…"))

        // =====================================================================
        // MARK: 13. Waveform overview
        // =====================================================================
        let waveform = makeWaveform(samples: samples, buckets: 480)
        progress?(1.0, L10n.t("Listo"))
        return Analysis(bpm: (bpm * 10).rounded() / 10, beats: grid, chords: chords,
                        keyRoot: key.root, keyIsMinor: key.isMinor, waveform: waveform,
                        analyzedAt: Date(), beatsPerBar: 4)
    }

    // MARK: - Key detection

    static func detectKey(chroma: [Float], chords: [String] = [], durations: [Float] = []) -> MusicalKey {
        let majorProfile: [Double] = [6.35, 2.23, 3.48, 2.33, 4.38, 4.09, 2.52, 5.19, 2.39, 3.66, 2.29, 2.88]
        let minorProfile: [Double] = [6.33, 2.68, 3.52, 5.38, 2.60, 3.53, 2.54, 4.75, 3.98, 2.69, 3.34, 3.17]
        let c = chroma.map { Double($0) }
        let paddedDurations = durations + [Float](repeating: 0.5, count: max(0, chords.count - durations.count))
        let parsed: [(ChordSymbol, Double)] = zip(chords, paddedDurations).compactMap { name, dur in
            guard let ch = ChordSymbol(canonical: name), !ch.isNone else { return nil }
            return (ch, Double(dur))
        }
        let totalWeight = parsed.reduce(0.0) { $0 + $1.1 }
        let firstChord = parsed.first?.0
        let lastChord = parsed.last?.0

        var best = MusicalKey(root: 0, isMinor: false)
        var bestScore = -Double.greatestFiniteMagnitude
        for tonic in 0..<12 {
            for (isMinor, profile) in [(false, majorProfile), (true, minorProfile)] {
                var rotated = [Double](repeating: 0, count: 12)
                for pc in 0..<12 {
                    rotated[pc] = profile[(pc - tonic + 12) % 12]
                }
                let corr = pearson(c, rotated)

                let steps = isMinor ? [0, 2, 3, 5, 7, 8, 10, 11] : [0, 2, 4, 5, 7, 9, 11]
                let scale = Set(steps.map { (tonic + $0) % 12 })
                var fit = 0.8
                if totalWeight > 0 {
                    var sum = 0.0
                    for (chord, dur) in parsed {
                        let pcs = chord.pitchClasses
                        if pcs.isEmpty { continue }
                        let inside = pcs.filter { scale.contains($0) }.count
                        sum += dur * Double(inside) / Double(pcs.count)
                    }
                    fit = sum / totalWeight
                }
                var score = 0.45 * corr + 0.55 * fit
                if let f = firstChord, f.root == tonic { score += 0.05 }
                if let l = lastChord, l.root == tonic { score += 0.035 }
                if let f = firstChord, f.root == tonic {
                    let isMinorTriad = f.quality == .minor || f.quality == .minor7 || f.quality == .diminished
                    if isMinorTriad == isMinor { score += 0.03 } else { score -= 0.015 }
                }
                if score > bestScore {
                    bestScore = score
                    best = MusicalKey(root: tonic, isMinor: isMinor)
                }
            }
        }
        return best
    }

    private static func pearson(_ a: [Double], _ b: [Double]) -> Double {
        let n = Double(a.count)
        var ma = 0.0, mb = 0.0
        for i in 0..<a.count { ma += a[i]; mb += b[i] }
        ma /= n; mb /= n
        var num = 0.0, da = 0.0, db = 0.0
        for i in 0..<a.count {
            let x = a[i] - ma, y = b[i] - mb
            num += x * y; da += x * x; db += y * y
        }
        let den = sqrt(da * db)
        return den > 1e-12 ? num / den : 0
    }

    // MARK: - Waveform

    public static func makeWaveform(samples: [Float], buckets: Int = 480) -> [Float] {
        guard !samples.isEmpty, buckets > 0 else { return [] }
        var peaks = [Float](repeating: 0, count: buckets)
        let per = max(1, samples.count / buckets)
        var globalPeak: Float = 0
        for i in 0..<buckets {
            let start = i * per
            let end = min(samples.count, start + per)
            var mx: Float = 0
            if start < end {
                var j = start
                while j < end { let v = abs(samples[j]); if v > mx { mx = v }; j += 1 }
            }
            peaks[i] = mx
            if mx > globalPeak { globalPeak = mx }
        }
        if globalPeak > 0 { for i in 0..<buckets { peaks[i] /= globalPeak } }
        return peaks
    }

    private static func fallbackAnalysis(duration: Double) -> Analysis {
        let count = max(4, (Int(max(2.0, duration) / 0.5) + 3) / 4 * 4)
        let b = (0..<count).map { Double($0) * 0.5 }
        return Analysis(bpm: 120, beats: b, chords: [String](repeating: "N.C.", count: count),
                        keyRoot: 0, keyIsMinor: false, waveform: [])
    }

    private static func debugLog(_ text: String) {
        if let data = text.data(using: .utf8) {
            FileHandle.standardError.write(data)
        }
    }

    // MARK: - Parameters

    struct Params {
        // Chroma analysis (fine frequency resolution: 2.7 Hz bins, 4096-sample Hann window).
        var chromaWindow = 4096
        var chromaFFT = 16384
        var chromaHop = 512
        var maxFreq = 2250.0
        var bassMaxMidi = 55

        // Onset analysis (short window for tight timing).
        var onsetWindow = 1024
        var onsetFFT = 2048
        var onsetHop = 256
        var onsetMaxFreq = 5000.0
        var lowBandHz = 170.0
        var fluxLogGain: Float = 60
        var onsetLatencySamples = 512

        var silenceRMS: Float = 0.003
        var emissionScale: Float = 24
        var stayBonus: Float = 2.0
        var bassRootWeight: Float = 0.22
        var noneScore: Float = 0.42
        var tempoCenter = 110.0
        var tempoSigma = 0.9
        var minBPM = 55.0
        var maxBPM = 200.0
        var tightness: Float = 100
    }
}
