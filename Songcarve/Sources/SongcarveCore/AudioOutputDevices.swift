import Foundation
import CoreAudio
import AudioToolbox

/// CoreAudio output device descriptor used by the player and settings/transport UI.
public struct AudioOutputDevice: Identifiable, Hashable, Sendable {
    public let id: AudioDeviceID
    public let uid: String
    public let name: String
    public let isDefault: Bool
    public let sampleRate: Double
    public let outputChannels: Int

    public init(id: AudioDeviceID, uid: String, name: String, isDefault: Bool, sampleRate: Double, outputChannels: Int) {
        self.id = id
        self.uid = uid
        self.name = name
        self.isDefault = isDefault
        self.sampleRate = sampleRate
        self.outputChannels = outputChannels
    }
}

/// Thin CoreAudio HAL helpers: enumerate output-capable devices, query the default device, read device
/// latency properties and observe hot-plug / default-device changes. All functions are safe to call from
/// the main actor; listener blocks are delivered on the provided queue.
public enum AudioOutputDevices {

    private static let systemObject = AudioObjectID(kAudioObjectSystemObject)

    public static func defaultOutputDeviceID() -> AudioDeviceID {
        var deviceID = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectGetPropertyData(systemObject, &address, 0, nil, &size, &deviceID)
        return status == noErr ? deviceID : 0
    }

    public static func allOutputDevices() -> [AudioOutputDevice] {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(systemObject, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        let count = Int(size) / MemoryLayout<AudioDeviceID>.size
        guard count > 0 else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(systemObject, &address, 0, nil, &size, &ids) == noErr else { return [] }
        let defaultID = defaultOutputDeviceID()
        var devices: [AudioOutputDevice] = []
        for id in ids where id != 0 {
            guard isAlive(id) else { continue }
            let channels = outputChannelCount(id)
            guard channels > 0 else { continue }
            let name = stringProperty(id, selector: kAudioObjectPropertyName) ?? L10n.t("Dispositivo de salida")
            let uid = stringProperty(id, selector: kAudioDevicePropertyDeviceUID) ?? String(id)
            let rate = nominalSampleRate(id)
            devices.append(AudioOutputDevice(id: id, uid: uid, name: name, isDefault: id == defaultID,
                                             sampleRate: rate, outputChannels: channels))
        }
        return devices.sorted { a, b in
            if a.isDefault != b.isDefault { return a.isDefault }
            return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        }
    }

    public static func deviceName(for id: AudioDeviceID) -> String? {
        guard id != 0 else { return nil }
        return stringProperty(id, selector: kAudioObjectPropertyName)
    }

    /// Total hardware output latency in seconds: device latency + safety offset + IO buffer, converted with
    /// the device's nominal sample rate. This complements `AVAudioEngine`'s presentation latency and
    /// `AVAudioUnitTimePitch.latency`.
    public static func hardwareOutputLatencySeconds(deviceID: AudioDeviceID) -> Double {
        guard deviceID != 0 else { return 0 }
        let rate = nominalSampleRate(deviceID)
        guard rate > 0 else { return 0 }
        let latency = uint32Property(deviceID, selector: kAudioDevicePropertyLatency, scope: kAudioObjectPropertyScopeOutput)
            ?? uint32Property(deviceID, selector: kAudioDevicePropertyLatency, scope: kAudioObjectPropertyScopeGlobal) ?? 0
        let safety = uint32Property(deviceID, selector: kAudioDevicePropertySafetyOffset, scope: kAudioObjectPropertyScopeOutput)
            ?? uint32Property(deviceID, selector: kAudioDevicePropertySafetyOffset, scope: kAudioObjectPropertyScopeGlobal) ?? 0
        let buffer = uint32Property(deviceID, selector: kAudioDevicePropertyBufferFrameSize, scope: kAudioObjectPropertyScopeGlobal)
            ?? uint32Property(deviceID, selector: kAudioDevicePropertyBufferFrameSize, scope: kAudioObjectPropertyScopeOutput) ?? 0
        let totalFrames = Double(latency) + Double(safety) + Double(buffer)
        return min(0.5, max(0, totalFrames / rate))
    }

    // MARK: Raw property helpers

    public static func isAlive(_ id: AudioDeviceID) -> Bool {
        guard let alive = uint32Property(id, selector: kAudioDevicePropertyDeviceIsAlive, scope: kAudioObjectPropertyScopeGlobal) else {
            return true
        }
        return alive != 0
    }

    private static func outputChannelCount(_ id: AudioDeviceID) -> Int {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreamConfiguration,
            mScope: kAudioObjectPropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &address, 0, nil, &size) == noErr, size > 0 else { return 0 }
        let raw = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { raw.deallocate() }
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, raw) == noErr else { return 0 }
        let list = UnsafeMutableAudioBufferListPointer(raw.assumingMemoryBound(to: AudioBufferList.self))
        return list.reduce(0) { $0 + Int($1.mNumberChannels) }
    }

    private static func nominalSampleRate(_ id: AudioDeviceID) -> Double {
        var rate: Float64 = 0
        var size = UInt32(MemoryLayout<Float64>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyNominalSampleRate,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectGetPropertyData(id, &address, 0, nil, &size, &rate)
        return status == noErr ? rate : 0
    }

    private static func uint32Property(_ id: AudioDeviceID, selector: AudioObjectPropertySelector,
                                       scope: AudioObjectPropertyScope) -> UInt32? {
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
        let status = AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value)
        return status == noErr ? value : nil
    }

    private static func stringProperty(_ id: AudioDeviceID, selector: AudioObjectPropertySelector) -> String? {
        var cfString: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        let status = AudioObjectGetPropertyData(id, &address, 0, nil, &size, &cfString)
        guard status == noErr, let value = cfString?.takeRetainedValue() else { return nil }
        let text = value as String
        return text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : text
    }
}
