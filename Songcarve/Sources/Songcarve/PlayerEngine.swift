import Foundation
import AVFoundation
import AudioToolbox
import CoreAudio
import Combine
import QuartzCore
import SongcarveCore

/// AVAudioEngine-based playback:
/// - normal mode: one player node with the full mix
/// - stem mode (IA separated): four synced player nodes (vocals, drums, bass, other) with live mute / solo / volume
/// - pitch-preserving tempo changes, bar loops and a one-bar count-in
@MainActor
final class PlayerEngine: ObservableObject {

    @Published private(set) var isPlaying = false
    @Published private(set) var currentTime: Double = 0
    @Published private(set) var duration: Double = 0
    @Published private(set) var isCountingIn = false
    @Published private(set) var countInRemaining: Double = 0
    @Published private(set) var isReady = false
    @Published private(set) var rate: Double = 1.0
    @Published private(set) var loopRange: ClosedRange<Double>?
    @Published private(set) var isStemMode = false
    @Published private(set) var outputDevices: [AudioOutputDevice] = []
    @Published private(set) var outputDeviceID: AudioDeviceID = 0
    @Published private(set) var outputDeviceName: String = ""
    @Published private(set) var outputLatencySeconds: Double = 0
    @Published private(set) var followsSystemDefault: Bool = true

    /// Manual visual-sync offset in seconds. Positive values advance the visual clock (cursor) relative to audio.
    var manualOffsetSeconds: Double = 0

    // Stem mixer state (only meaningful in stem mode).
    @Published var stemMuted: Set<Stem> = []
    @Published var stemSolo: Set<Stem> = []
    @Published var stemVolumes: [Stem: Double] = PlayerEngine.defaultVolumes

    @Published var volume: Double = 0.9 {
        didSet { engine.mainMixerNode.outputVolume = Float(max(0, min(1, volume))) }
    }

    /// Called on the main actor with a user-presentable message if audio output fails.
    var onError: ((String) -> Void)?
    /// License/preview guard checked every time a new audio segment is about to start.
    var canStartPlayback: (() -> Bool)?
    /// Called on the main actor when playback is blocked by the guard (for example, the preview has run out).
    var onPlaybackBlocked: (() -> Void)?
    /// Called on the main actor when the output route changes in hot (disconnect / system default change).
    var onOutputDeviceChanged: ((String) -> Void)?

    static let defaultVolumes: [Stem: Double] = [.vocals: 1, .drums: 1, .bass: 1, .other: 1]
    private let stemOrder: [Stem] = [.vocals, .drums, .bass, .other]

    private let engine = AVAudioEngine()
    /// One player node per stem (index 0 is also the single player in normal mode).
    private let players: [AVAudioPlayerNode] = (0..<4).map { _ in AVAudioPlayerNode() }
    private let clickPlayer = AVAudioPlayerNode()
    private let stemMixer = AVAudioMixerNode()
    private let timePitch = AVAudioUnitTimePitch()
    private var files: [AVAudioFile] = []
    private var loadedURL: URL?
    private var loadedFileURL: URL?
    private var loadedStemURLs: [Stem: URL]?
    private var timer: Timer?
    private var deviceListenerBlock: AudioObjectPropertyListenerBlock?
    private var defaultDeviceListenerBlock: AudioObjectPropertyListenerBlock?
    private var isSwitchingOutput = false

    // Transport clock. The authoritative clock is derived from the audio render thread (player sample time,
    // corrected for the latency of the time-pitch unit and the output device) so the playhead stays locked
    // to what is actually heard. The wall-clock anchor is kept as a fallback for when audio is not rendering.
    private var anchorSongTime: Double = 0
    private var anchorHostTime: Double = 0
    /// Song time at sample 0 of the player segment that is currently scheduled/rendered.
    private var segmentStartSong: Double = 0
    private var scheduledEnd: Double = 0
    private var generation: Int = 0
    private var canResume = false

    private var clickFormat: AVAudioFormat?
    private var normalClick: AVAudioPCMBuffer?
    private var accentClick: AVAudioPCMBuffer?

    // MARK: Init

    init() {
        for player in players {
            engine.attach(player)
        }
        engine.attach(stemMixer)
        engine.attach(timePitch)
        engine.attach(clickPlayer)
        timePitch.rate = 1.0
        let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)
        clickFormat = format
        if let format {
            engine.connect(clickPlayer, to: engine.mainMixerNode, format: format)
        }
        normalClick = makeClick(frequency: 1000, format: format)
        accentClick = makeClick(frequency: 1560, format: format)
        engine.mainMixerNode.outputVolume = Float(volume)
        configureInitialOutputDevice()
        startAudioDeviceObservation()
    }

    // MARK: Output device management

    private static let outputDeviceDefaultsKey = "songcarve.outputDeviceUID"

    private func configureInitialOutputDevice() {
        let devices = AudioOutputDevices.allOutputDevices()
        outputDevices = devices
        let defaultID = AudioOutputDevices.defaultOutputDeviceID()
        var targetID = defaultID
        var follow = true
        if let savedUID = UserDefaults.standard.string(forKey: Self.outputDeviceDefaultsKey),
           let saved = devices.first(where: { $0.uid == savedUID }) {
            targetID = saved.id
            follow = false
        }
        let target = devices.first(where: { $0.id == targetID })
            ?? devices.first(where: { $0.id == defaultID })
            ?? devices.first
        guard let target else {
            outputLatencySeconds = deviceOutputLatencySeconds()
            return
        }
        let status = applyOutputDeviceToOutputUnit(target.id)
        if status == noErr {
            outputDeviceID = target.id
            outputDeviceName = target.name
            followsSystemDefault = follow
        } else if target.id != defaultID, let fallback = devices.first(where: { $0.id == defaultID }) ?? devices.first,
                  applyOutputDeviceToOutputUnit(fallback.id) == noErr {
            outputDeviceID = fallback.id
            outputDeviceName = fallback.name
            followsSystemDefault = true
            UserDefaults.standard.removeObject(forKey: Self.outputDeviceDefaultsKey)
        }
        outputLatencySeconds = deviceOutputLatencySeconds()
    }

    private func applyOutputDeviceToOutputUnit(_ id: AudioDeviceID) -> OSStatus {
        guard id != 0, let unit = engine.outputNode.audioUnit else { return -50 }
        var deviceID = id
        return AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0,
                                    &deviceID, UInt32(MemoryLayout<AudioDeviceID>.size))
    }

    private func startAudioDeviceObservation() {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var devicesAddress = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let devicesBlock: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor in self?.handleAudioDevicesChanged() }
        }
        if AudioObjectAddPropertyListenerBlock(system, &devicesAddress, DispatchQueue.main, devicesBlock) == noErr {
            deviceListenerBlock = devicesBlock
        }
        var defaultAddress = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let defaultBlock: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor in self?.handleAudioDevicesChanged() }
        }
        if AudioObjectAddPropertyListenerBlock(system, &defaultAddress, DispatchQueue.main, defaultBlock) == noErr {
            defaultDeviceListenerBlock = defaultBlock
        }
    }

    private func handleAudioDevicesChanged() {
        guard !isSwitchingOutput else { return }
        let devices = AudioOutputDevices.allOutputDevices()
        outputDevices = devices
        let defaultID = AudioOutputDevices.defaultOutputDeviceID()
        if followsSystemDefault {
            if defaultID != 0, defaultID != outputDeviceID {
                let previous = outputDeviceName
                if switchOutputDevice(to: defaultID) {
                    let message = TF("Salida de audio cambiada a «%@» (antes «%@»).", outputDeviceName, previous)
                    onOutputDeviceChanged?(message)
                }
            }
        } else if !devices.contains(where: { $0.id == outputDeviceID }) {
            let previous = outputDeviceName
            let fallback = defaultID != 0 ? defaultID : (devices.first?.id ?? 0)
            if fallback != 0, switchOutputDevice(to: fallback) {
                followsSystemDefault = true
                UserDefaults.standard.removeObject(forKey: Self.outputDeviceDefaultsKey)
                let message = TF("«%@» se desconectó. Salida cambiada a «%@».", previous, outputDeviceName)
                onOutputDeviceChanged?(message)
            } else {
                onOutputDeviceChanged?(T("El dispositivo de salida se desconectó y no hay otro disponible."))
            }
        }
        outputLatencySeconds = deviceOutputLatencySeconds()
    }

    /// Refreshes the output device list (safe to call from the UI). Publishes only when something changed.
    func refreshOutputDevices() {
        let devices = AudioOutputDevices.allOutputDevices()
        if devices != outputDevices { outputDevices = devices }
        if let current = devices.first(where: { $0.id == outputDeviceID }), current.name != outputDeviceName {
            outputDeviceName = current.name
        }
        let latency = deviceOutputLatencySeconds()
        if abs(latency - outputLatencySeconds) > 0.0005 { outputLatencySeconds = latency }
    }

    /// Selects a concrete output device, preserving playback state, position, loop, speed and stem mix.
    @discardableResult
    func selectOutputDevice(_ device: AudioOutputDevice) -> Bool {
        guard device.id != 0 else { return false }
        let ok = switchOutputDevice(to: device.id)
        if ok {
            followsSystemDefault = false
            UserDefaults.standard.set(device.uid, forKey: Self.outputDeviceDefaultsKey)
        }
        return ok
    }

    /// Returns to following the macOS system default output device.
    @discardableResult
    func useSystemDefaultOutputDevice() -> Bool {
        let defaultID = AudioOutputDevices.defaultOutputDeviceID()
        guard defaultID != 0 else { return false }
        let ok = switchOutputDevice(to: defaultID)
        if ok {
            followsSystemDefault = true
            UserDefaults.standard.removeObject(forKey: Self.outputDeviceDefaultsKey)
        }
        return ok
    }

    @discardableResult
    private func switchOutputDevice(to id: AudioDeviceID) -> Bool {
        guard id != 0 else { return false }
        guard !isSwitchingOutput else { return false }
        if id == outputDeviceID && engine.isRunning {
            outputLatencySeconds = deviceOutputLatencySeconds()
            return true
        }
        isSwitchingOutput = true
        defer { isSwitchingOutput = false }

        let savedTime = isPlaying ? liveTime() : currentTime
        let wasPlaying = isPlaying
        let savedRate = rate
        let savedLoop = loopRange
        let savedCanResume = canResume
        let savedFileURL = loadedFileURL
        let savedStemURLs = loadedStemURLs
        let savedMuted = stemMuted
        let savedSolo = stemSolo
        let savedVolumes = stemVolumes
        let savedIsStemMode = isStemMode
        let savedDuration = duration
        let oldID = outputDeviceID

        stopTimer()
        generation += 1
        for player in players { player.stop() }
        clickPlayer.stop()
        engine.stop()
        isPlaying = false
        isCountingIn = false
        countInRemaining = 0

        let status = applyOutputDeviceToOutputUnit(id)
        if status != noErr {
            if oldID != 0 { _ = applyOutputDeviceToOutputUnit(oldID) }
            restoreAfterFailedDeviceSwitch(time: savedTime, loop: savedLoop, rate: savedRate,
                                           wasPlaying: wasPlaying, canResume: savedCanResume,
                                           muted: savedMuted, solo: savedSolo, volumes: savedVolumes,
                                           isStemMode: savedIsStemMode, duration: savedDuration,
                                           fileURL: savedFileURL, stemURLs: savedStemURLs)
            onError?(TF("No se pudo seleccionar el dispositivo de salida (código %d).", status))
            return false
        }

        outputDeviceID = id
        outputDeviceName = AudioOutputDevices.deviceName(for: id) ?? outputDeviceName
        outputLatencySeconds = deviceOutputLatencySeconds()
        timePitch.rate = Float(savedRate)
        stemMuted = savedMuted
        stemSolo = savedSolo
        stemVolumes = savedVolumes
        duration = savedDuration
        loopRange = savedLoop
        loadedFileURL = savedFileURL
        loadedStemURLs = savedStemURLs
        isStemMode = savedIsStemMode

        guard !files.isEmpty else {
            currentTime = min(duration, max(0, savedTime))
            canResume = savedCanResume
            anchorSongTime = currentTime
            return true
        }

        connectCurrentGraph()
        engine.prepare()
        do {
            try engine.start()
            isReady = true
            outputLatencySeconds = deviceOutputLatencySeconds()
        } catch {
            isReady = false
            onError?(L10n.t("No se pudo iniciar la salida de audio: %@", error.localizedDescription))
            return false
        }
        currentTime = min(duration, max(0, savedTime))
        anchorSongTime = currentTime
        scheduledEnd = savedLoop?.upperBound ?? duration
        if wasPlaying {
            canResume = false
            beginPlayback(from: currentTime, countIn: false, bpm: 0, beatsPerBar: 4, skipGuard: true)
        } else {
            canResume = savedCanResume
        }
        return true
    }

    private func restoreAfterFailedDeviceSwitch(time: Double, loop: ClosedRange<Double>?, rate savedRate: Double,
                                                wasPlaying: Bool, canResume savedCanResume: Bool,
                                                muted: Set<Stem>, solo: Set<Stem>, volumes: [Stem: Double],
                                                isStemMode savedIsStemMode: Bool, duration savedDuration: Double,
                                                fileURL: URL?, stemURLs: [Stem: URL]?) {
        timePitch.rate = Float(savedRate)
        stemMuted = muted
        stemSolo = solo
        stemVolumes = volumes
        isStemMode = savedIsStemMode
        duration = savedDuration
        loopRange = loop
        loadedFileURL = fileURL
        loadedStemURLs = stemURLs
        currentTime = min(duration, max(0, time))
        anchorSongTime = currentTime
        scheduledEnd = loop?.upperBound ?? duration
        guard !files.isEmpty else {
            canResume = savedCanResume
            return
        }
        connectCurrentGraph()
        engine.prepare()
        do {
            try engine.start()
            isReady = true
            outputLatencySeconds = deviceOutputLatencySeconds()
            if wasPlaying {
                beginPlayback(from: currentTime, countIn: false, bpm: 0, beatsPerBar: 4, skipGuard: true)
            } else {
                canResume = savedCanResume
            }
        } catch {
            isReady = false
        }
    }

    private func connectCurrentGraph() {
        disconnectGraph()
        if isStemMode, files.count == stemOrder.count {
            let format = files[0].processingFormat
            for (index, file) in files.enumerated() {
                engine.connect(players[index], to: stemMixer, format: file.processingFormat)
            }
            engine.connect(stemMixer, to: timePitch, format: format)
            engine.connect(timePitch, to: engine.mainMixerNode, format: format)
            applyStemGains()
        } else if let file = files.first {
            engine.connect(players[0], to: timePitch, format: file.processingFormat)
            engine.connect(timePitch, to: engine.mainMixerNode, format: file.processingFormat)
            players[0].volume = 1.0
        }
    }

    private func deviceOutputLatencySeconds() -> Double {
        let pitch = max(0, timePitch.latency)
        let enginePresentation = max(0, engine.outputNode.presentationLatency)
        let hardware = AudioOutputDevices.hardwareOutputLatencySeconds(deviceID: outputDeviceID)
        return min(0.65, pitch + enginePresentation + hardware)
    }

    // MARK: Loading

    /// Loads a single audio file (full mix) for playback.
    @discardableResult
    func load(url: URL, duration: Double) -> Bool {
        resetTransportState()
        guard let newFile = try? AVAudioFile(forReading: url) else {
            files = []
            loadedURL = nil
            isReady = false
            onError?(L10n.t("No se pudo abrir el audio para reproducción."))
            return false
        }
        files = [newFile]
        loadedURL = url
        loadedFileURL = url
        loadedStemURLs = nil
        isStemMode = false
        let fileDuration = Double(newFile.length) / newFile.processingFormat.sampleRate
        self.duration = duration > 0 ? min(duration, fileDuration) : fileDuration
        currentTime = 0
        anchorSongTime = 0
        scheduledEnd = self.duration
        resetStemState()

        disconnectGraph()
        engine.connect(players[0], to: timePitch, format: newFile.processingFormat)
        engine.connect(timePitch, to: engine.mainMixerNode, format: newFile.processingFormat)
        players[0].volume = 1.0
        return startEngine()
    }

    /// Loads four separated stem files (vocals, drums, bass, other) and plays them in sync through the stem mixer.
    @discardableResult
    func loadStems(_ urls: [Stem: URL], duration: Double) -> Bool {
        resetTransportState()
        var loaded: [AVAudioFile] = []
        for stem in stemOrder {
            guard let url = urls[stem], let file = try? AVAudioFile(forReading: url) else {
                files = []
                loadedURL = nil
                isReady = false
                isStemMode = false
                onError?(L10n.t("No se pudieron abrir las pistas separadas."))
                return false
            }
            loaded.append(file)
        }
        files = loaded
        loadedURL = urls[.vocals]
        loadedFileURL = nil
        loadedStemURLs = urls
        isStemMode = true
        let format = loaded[0].processingFormat
        let stemDuration = Double(loaded.map { $0.length }.min() ?? loaded[0].length) / format.sampleRate
        self.duration = duration > 0 ? min(duration, stemDuration) : stemDuration
        currentTime = 0
        anchorSongTime = 0
        scheduledEnd = self.duration
        resetStemState()

        disconnectGraph()
        for (index, file) in loaded.enumerated() {
            engine.connect(players[index], to: stemMixer, format: file.processingFormat)
        }
        engine.connect(stemMixer, to: timePitch, format: format)
        engine.connect(timePitch, to: engine.mainMixerNode, format: format)
        applyStemGains()
        return startEngine()
    }

    private func startEngine() -> Bool {
        timePitch.rate = Float(rate)
        engine.prepare()
        do {
            try engine.start()
            isReady = true
            outputLatencySeconds = deviceOutputLatencySeconds()
            return true
        } catch {
            isReady = false
            onError?(L10n.t("No se pudo iniciar la salida de audio: %@", error.localizedDescription))
            return false
        }
    }

    private func disconnectGraph() {
        engine.disconnectNodeOutput(players[0])
        engine.disconnectNodeOutput(players[1])
        engine.disconnectNodeOutput(players[2])
        engine.disconnectNodeOutput(players[3])
        engine.disconnectNodeOutput(stemMixer)
        engine.disconnectNodeOutput(timePitch)
    }

    private func resetTransportState() {
        stopTimer()
        generation += 1
        isPlaying = false
        isCountingIn = false
        canResume = false
        loopRange = nil
        clickPlayer.stop()
        for player in players { player.stop() }
        engine.stop()
    }

    private func resetStemState() {
        stemMuted = []
        stemSolo = []
        stemVolumes = PlayerEngine.defaultVolumes
    }

    private var activePlayers: [AVAudioPlayerNode] {
        let count = max(1, min(players.count, files.count))
        return Array(players[0..<count])
    }

    func unload() {
        resetTransportState()
        files = []
        loadedURL = nil
        loadedFileURL = nil
        loadedStemURLs = nil
        isReady = false
        isStemMode = false
        isPlaying = false
        currentTime = 0
        duration = 0
        resetStemState()
    }

    /// Updates the known duration (e.g. after analysis measured the real decoded length).
    func updateDuration(_ newDuration: Double) {
        guard newDuration > 0, !isPlaying else { return }
        duration = newDuration
        if currentTime > duration { currentTime = duration }
        scheduledEnd = duration
    }

    // MARK: Stem mixer controls

    func toggleStemMute(_ stem: Stem) {
        guard isStemMode else { return }
        if stemMuted.contains(stem) { stemMuted.remove(stem) } else { stemMuted.insert(stem) }
        applyStemGains()
    }

    func toggleStemSolo(_ stem: Stem) {
        guard isStemMode else { return }
        if stemSolo.contains(stem) { stemSolo.remove(stem) } else { stemSolo.insert(stem) }
        applyStemGains()
    }

    func setStemVolume(_ stem: Stem, _ value: Double) {
        stemVolumes[stem] = max(0, min(1.5, value))
        applyStemGains()
    }

    /// Clears mute/solo/volume changes (used by "Restablecer mezcla").
    func resetStemMix() {
        stemMuted = []
        stemSolo = []
        stemVolumes = PlayerEngine.defaultVolumes
        applyStemGains()
    }

    /// Effective linear gain of a stem, taking mute, solo and its fader into account.
    func stemGain(for stem: Stem) -> Double {
        let fader = stemVolumes[stem] ?? 1.0
        if stemMuted.contains(stem) { return 0 }
        if !stemSolo.isEmpty && !stemSolo.contains(stem) { return 0 }
        return fader
    }

    private func applyStemGains() {
        guard isStemMode, files.count == stemOrder.count else {
            if !players.isEmpty { players[0].volume = 1.0 }
            return
        }
        for (index, stem) in stemOrder.enumerated() where index < players.count {
            players[index].volume = Float(stemGain(for: stem))
        }
    }

    // MARK: Transport

    /// Play/pause. A fresh start (or start after seeking) can play a one-bar count-in.
    func togglePlay(countIn: Bool, bpm: Double, beatsPerBar: Int) {
        if isPlaying {
            pause()
            return
        }
        guard isReady, !files.isEmpty else { return }
        var start = currentTime
        if let loop = loopRange {
            if start < loop.lowerBound - 0.01 || start >= loop.upperBound - 0.05 {
                start = loop.lowerBound
            }
        } else if start >= duration - 0.05 {
            start = 0
        }
        let shouldCountIn = countIn && !canResume && bpm > 0
        beginPlayback(from: start, countIn: shouldCountIn, bpm: bpm, beatsPerBar: max(1, beatsPerBar))
    }

    func pause() {
        guard isPlaying else { return }
        let t = liveTime()
        generation += 1
        for player in players { player.stop() }
        clickPlayer.stop()
        stopTimer()
        isPlaying = false
        isCountingIn = false
        countInRemaining = 0
        currentTime = min(duration, max(0, t))
        canResume = true
    }

    func stop() {
        generation += 1
        for player in players { player.stop() }
        clickPlayer.stop()
        stopTimer()
        isPlaying = false
        isCountingIn = false
        canResume = false
        loopRange = nil
        currentTime = 0
        anchorSongTime = 0
        scheduledEnd = duration
    }

    /// Seeks to a time (seconds). Keeps playing if it was playing.
    func seek(to time: Double) {
        guard isReady else { return }
        let clamped = max(0, min(duration, time))
        if let loop = loopRange, clamped > loop.upperBound + 0.02 {
            loopRange = nil
        }
        if isPlaying {
            generation += 1
            for player in players { player.stop() }
            clickPlayer.stop()
            stopTimer()
            isPlaying = false
            isCountingIn = false
            currentTime = clamped
            canResume = false
            beginPlayback(from: clamped, countIn: false, bpm: 0, beatsPerBar: 4)
        } else {
            currentTime = clamped
            anchorSongTime = clamped
            canResume = false
        }
    }

    func setRate(_ newRate: Double) {
        let clamped = max(0.5, min(1.5, newRate))
        guard abs(clamped - rate) > 0.0001 else { return }
        if isPlaying && !isCountingIn {
            let t = liveTime()
            anchorSongTime = t
            anchorHostTime = CACurrentMediaTime()
        }
        rate = clamped
        timePitch.rate = Float(clamped)
    }

    /// Sets or clears the loop region.
    func setLoop(_ range: ClosedRange<Double>?) {
        guard isReady else { return }
        var newRange: ClosedRange<Double>? = nil
        if let r = range {
            let lo = max(0, min(duration, r.lowerBound))
            let hi = max(lo + 0.05, min(duration, r.upperBound))
            if hi - lo >= 0.1 && lo < duration - 0.05 {
                newRange = lo...min(hi, duration)
            }
        }
        let wasPlaying = isPlaying
        let t = wasPlaying ? liveTime() : currentTime
        loopRange = newRange
        if wasPlaying {
            generation += 1
            for player in players { player.stop() }
            clickPlayer.stop()
            stopTimer()
            isPlaying = false
            isCountingIn = false
            var start = t
            if let r = newRange {
                if start < r.lowerBound - 0.01 || start >= r.upperBound - 0.02 { start = r.lowerBound }
            }
            currentTime = start
            beginPlayback(from: start, countIn: false, bpm: 0, beatsPerBar: 4)
        } else if let r = newRange {
            if t < r.lowerBound - 0.01 || t >= r.upperBound - 0.02 {
                currentTime = r.lowerBound
                anchorSongTime = r.lowerBound
            }
            canResume = false
        }
    }

    // MARK: Core playback

    private func beginPlayback(from start: Double, countIn: Bool, bpm: Double, beatsPerBar: Int, skipGuard: Bool = false) {
        guard !files.isEmpty else { return }
        if !skipGuard, let canStartPlayback, !canStartPlayback() {
            isPlaying = false
            isCountingIn = false
            countInRemaining = 0
            onPlaybackBlocked?()
            return
        }
        if !engine.isRunning {
            do {
                try engine.start()
                outputLatencySeconds = deviceOutputLatencySeconds()
            } catch {
                onError?(L10n.t("No se pudo iniciar la salida de audio: %@", error.localizedDescription))
                return
            }
        }
        let clampedStart = max(0, min(duration, start))
        let now = CACurrentMediaTime()
        var delay = 0.0
        let useCountIn = countIn && bpm > 0
        if useCountIn {
            let beatInterval = (60.0 / bpm) / rate
            let lead = 0.12
            let barDuration = beatInterval * Double(beatsPerBar)
            let base = mach_absolute_time()
            for i in 0..<beatsPerBar {
                let buffer = i == 0 ? accentClick : normalClick
                guard let buffer else { continue }
                let seconds = lead + Double(i) * beatInterval
                let ticks = base + AVAudioTime.hostTime(forSeconds: seconds)
                clickPlayer.scheduleBuffer(buffer, at: AVAudioTime(hostTime: ticks), options: [])
            }
            clickPlayer.play()
            delay = lead + barDuration
            countInRemaining = delay
            isCountingIn = true
        } else {
            countInRemaining = 0
            isCountingIn = false
        }

        generation += 1
        let gen = generation
        scheduleSegments(from: clampedStart, generation: gen)

        if delay > 0 {
            // The time-pitch stage delays the audible signal by its own latency: start the players that much
            // earlier so the first beat of the song sounds exactly on the bar line after the count-in.
            let latency = outputLatency()
            let leadIn = min(latency, max(0, delay - 0.05))
            let ticks = mach_absolute_time() + AVAudioTime.hostTime(forSeconds: delay - leadIn)
            let when = AVAudioTime(hostTime: ticks)
            for player in activePlayers { player.play(at: when) }
        } else {
            for player in activePlayers { player.play() }
        }
        segmentStartSong = clampedStart
        anchorSongTime = clampedStart
        // With a count-in the downbeat is the bar line (audio starts early by the time-pitch latency so it
        // sounds exactly there); without it, sound only reaches the speakers after the processing latency.
        anchorHostTime = now + delay + (delay > 0 ? 0 : outputLatency())
        currentTime = clampedStart
        isPlaying = true
        canResume = false
        startTimer()
    }

    private func scheduleSegments(from start: Double, generation gen: Int) {
        guard let first = files.first else { return }
        let sampleRate = first.processingFormat.sampleRate
        let totalFrames = first.length
        let fileEnd = min(duration, Double(totalFrames) / sampleRate)
        var end = fileEnd
        if let loop = loopRange { end = min(loop.upperBound, fileEnd) }
        var startFrame = AVAudioFramePosition((start * sampleRate).rounded())
        var endFrame = AVAudioFramePosition((end * sampleRate).rounded())
        startFrame = max(0, min(totalFrames - 1, startFrame))
        endFrame = max(startFrame + 1, min(totalFrames, endFrame))
        if Double(startFrame) / sampleRate >= fileEnd - 0.01 { return }
        let frameCount = AVAudioFrameCount(endFrame - startFrame)
        scheduledEnd = Double(endFrame) / sampleRate

        for (index, file) in files.enumerated() where index < players.count {
            let player = players[index]
            let lastFrame = max(0, min(file.length - 1, endFrame - 1))
            let count = AVAudioFrameCount(max(1, min(AVAudioFramePosition(frameCount), lastFrame - startFrame + 1)))
            if index == 0 {
                player.scheduleSegment(file, startingFrame: startFrame, frameCount: count, at: nil,
                                       completionCallbackType: .dataPlayedBack) { [weak self] _ in
                    Task { @MainActor [weak self] in
                        self?.segmentFinished(generation: gen)
                    }
                }
            } else {
                player.scheduleSegment(file, startingFrame: startFrame, frameCount: count, at: nil)
            }
        }
    }

    private func segmentFinished(generation gen: Int) {
        guard gen == generation, isPlaying else { return }
        if let loop = loopRange {
            generation += 1
            let newGen = generation
            // Stopping resets each player's sample timeline to 0, which keeps the audio-derived clock exact
            // for the new iteration.
            for player in activePlayers { player.stop() }
            segmentStartSong = loop.lowerBound
            scheduleSegments(from: loop.lowerBound, generation: newGen)
            anchorSongTime = loop.lowerBound
            anchorHostTime = CACurrentMediaTime() + outputLatency()
            currentTime = loop.lowerBound
            for player in activePlayers { player.play() }
        } else {
            generation += 1
            stopTimer()
            for player in players { player.stop() }
            isPlaying = false
            canResume = false
            currentTime = duration
            scheduledEnd = duration
        }
    }

    // MARK: Clock

    /// Total latency between the samples rendered by the player nodes and the sound reaching the speakers:
    /// time-pitch DSP latency + engine output presentation latency + hardware device latency/safety/buffer.
    private func outputLatency() -> Double {
        deviceOutputLatencySeconds()
    }

    /// Song position that is being heard at wall-clock time `now`, derived from the audio render thread.
    /// Returns nil until valid render timestamps exist.
    private func audioClockTime(at now: Double) -> Double? {
        guard isPlaying, !files.isEmpty, let ref = activePlayers.first else { return nil }
        let sampleRate = files[0].processingFormat.sampleRate
        guard sampleRate > 0,
              let nodeTime = ref.lastRenderTime, nodeTime.isHostTimeValid,
              let playerTime = ref.playerTime(forNodeTime: nodeTime), playerTime.isSampleTimeValid else { return nil }
        let nodeHost = AVAudioTime.seconds(forHostTime: nodeTime.hostTime)
        // Source seconds rendered up to the node timestamp, plus what has been rendered since, minus the
        // processing/output latency: that is the audio currently leaving the speakers.
        let rendered = Double(playerTime.sampleTime) / sampleRate
        let audible = rendered + (now - nodeHost - outputLatency()) * rate
        let t = segmentStartSong + audible
        let upper = scheduledEnd > segmentStartSong ? scheduledEnd : duration
        return min(max(segmentStartSong, t), upper)
    }

    /// Current song position, locked to the audio clock whenever audio is actually rendering.
    private func liveTime(at now: Double = CACurrentMediaTime()) -> Double {
        if let audio = audioClockTime(at: now) { return audio }
        if now < anchorHostTime { return anchorSongTime }
        let t = anchorSongTime + (now - anchorHostTime) * rate
        return min(max(0, t), scheduledEnd > 0 ? scheduledEnd : duration)
    }

    private func liveTime() -> Double { liveTime(at: CACurrentMediaTime()) }

    /// Song position for the smooth visual playhead. Reads the audio clock directly, so the cursor view can
    /// animate at display refresh rate without publishing a state change to the rest of the UI on every frame.
    /// Includes the manual visual-sync offset (ms persisted per song / global) and is clamped to the song.
    func playheadTime(at now: Double = CACurrentMediaTime()) -> Double {
        let base = isPlaying ? liveTime(at: now) : currentTime
        let shifted = base + manualOffsetSeconds
        if duration > 0 { return min(max(0, shifted), duration) }
        return max(0, shifted)
    }

    /// Host time at which the frame described by a SwiftUI `TimelineView` will be presented, accounting for
    /// display cadence / compositor latency (bounded to a single 50 ms window).
    nonisolated static func displayHostTime(for timelineDate: Date, now: Double = CACurrentMediaTime()) -> Double {
        let untilDisplay = timelineDate.timeIntervalSinceReferenceDate - Date().timeIntervalSinceReferenceDate
        return now + max(0, min(0.05, untilDisplay))
    }

    private func startTimer() {
        stopTimer()
        let t = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick(at: CACurrentMediaTime()) }
        }
        t.tolerance = 0.002
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func tick(at now: Double) {
        guard isPlaying else { return }
        if isCountingIn {
            let remaining = anchorHostTime - now
            if remaining > 0 {
                countInRemaining = remaining
                return
            }
            countInRemaining = 0
            isCountingIn = false
        }
        let t = liveTime(at: now)
        if abs(t - currentTime) > 0.0002 || t == 0 {
            currentTime = t
        }
    }

    // MARK: Click sound

    private func makeClick(frequency: Double, format: AVAudioFormat?) -> AVAudioPCMBuffer? {
        guard let format else { return nil }
        let sr = format.sampleRate
        let frames = AVAudioFrameCount(sr * 0.055)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
              let channel = buffer.floatChannelData?[0] else { return nil }
        buffer.frameLength = frames
        for i in 0..<Int(frames) {
            let t = Double(i) / sr
            let env = exp(-t / 0.012)
            let tone = sin(2 * .pi * frequency * t) + 0.35 * sin(2 * .pi * frequency * 2.0 * t)
            channel[i] = Float(tone * env * 0.55)
        }
        return buffer
    }
}
