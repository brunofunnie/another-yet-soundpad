import CoreAudio
import Foundation
import os

@MainActor
final class AudioDeviceManager: ObservableObject {
    @Published private(set) var devices: [AudioDevice] = []

    private static let logger = Logger(subsystem: "com.funnietech.soundboard", category: "audio")

    var inputDevices: [AudioDevice] { AudioDevice.inputs(from: devices) }
    var outputDevices: [AudioDevice] { AudioDevice.outputs(from: devices) }
    var blackHole: AudioDevice? { AudioDevice.blackHole(in: devices) }
    var virtualMicCandidates: [AudioDevice] { AudioDevice.virtualMicCandidates(in: devices) }

    init() {
        refresh()
        installHotPlugListener()
    }

    func refresh() {
        devices = Self.allDevices()
    }

    func device(uid: String) -> AudioDevice? {
        devices.first { $0.uid == uid }
    }

    /// Test seam: replaces the published device list without touching CoreAudio.
    func setDevicesForTesting(_ devices: [AudioDevice]) {
        self.devices = devices
    }

    // MARK: - CoreAudio

    nonisolated static func allDevices() -> [AudioDevice] {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var dataSize: UInt32 = 0
        let systemObject = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(systemObject, &address, 0, nil, &dataSize) == noErr else { return [] }
        let count = Int(dataSize) / MemoryLayout<AudioDeviceID>.size
        var ids = [AudioDeviceID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(systemObject, &address, 0, nil, &dataSize, &ids) == noErr else { return [] }
        return ids.compactMap { makeDevice(id: $0) }
    }

    nonisolated static func defaultInputID() -> AudioDeviceID? {
        defaultDeviceID(selector: kAudioHardwarePropertyDefaultInputDevice)
    }

    nonisolated static func defaultOutputID() -> AudioDeviceID? {
        defaultDeviceID(selector: kAudioHardwarePropertyDefaultOutputDevice)
    }

    private nonisolated static func defaultDeviceID(selector: AudioObjectPropertySelector) -> AudioDeviceID? {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var deviceID = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &deviceID)
        return status == noErr && deviceID != 0 ? deviceID : nil
    }

    private nonisolated static func makeDevice(id: AudioDeviceID) -> AudioDevice? {
        guard let name = stringProperty(id, selector: kAudioObjectPropertyName),
              let uid = stringProperty(id, selector: kAudioDevicePropertyDeviceUID) else { return nil }
        return AudioDevice(
            id: id,
            uid: uid,
            name: name,
            hasInput: channelCount(id, scope: kAudioObjectPropertyScopeInput) > 0,
            hasOutput: channelCount(id, scope: kAudioObjectPropertyScopeOutput) > 0)
    }

    private nonisolated static func stringProperty(_ id: AudioDeviceID, selector: AudioObjectPropertySelector) -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var value: CFString?
        var size = UInt32(MemoryLayout<CFString?>.size)
        let status = withUnsafeMutablePointer(to: &value) {
            AudioObjectGetPropertyData(id, &address, 0, nil, &size, $0)
        }
        guard status == noErr, let value else { return nil }
        return value as String
    }

    private nonisolated static func channelCount(_ id: AudioDeviceID, scope: AudioObjectPropertyScope) -> Int {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreamConfiguration,
            mScope: scope,
            mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &address, 0, nil, &size) == noErr, size > 0 else { return 0 }
        let raw = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { raw.deallocate() }
        let listPointer = raw.assumingMemoryBound(to: AudioBufferList.self)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, listPointer) == noErr else { return 0 }
        return UnsafeMutableAudioBufferListPointer(listPointer).reduce(0) { $0 + Int($1.mNumberChannels) }
    }

    private func installHotPlugListener() {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        let status = AudioObjectAddPropertyListenerBlock(
            AudioObjectID(kAudioObjectSystemObject), &address, DispatchQueue.main
        ) { [weak self] _, _ in
            MainActor.assumeIsolated {
                self?.refresh()
            }
        }
        if status != noErr {
            Self.logger.error("Failed to install hot-plug listener: OSStatus \(status)")
        }
    }
}
