import AVFoundation
import AudioToolbox

enum AudioEngineError: Error {
    case noAudioUnit
    case deviceBindFailed(OSStatus)
    case aggregateCreationFailed
}

extension AVAudioIONode {
    /// Binds this IO node's underlying AUHAL to a specific device.
    /// Must be called while the engine is stopped.
    func bind(to deviceID: AudioDeviceID) throws {
        guard let audioUnit else { throw AudioEngineError.noAudioUnit }
        var id = deviceID
        let status = AudioUnitSetProperty(
            audioUnit,
            kAudioOutputUnitProperty_CurrentDevice,
            kAudioUnitScope_Global,
            0,
            &id,
            UInt32(MemoryLayout<AudioDeviceID>.size))
        guard status == noErr else { throw AudioEngineError.deviceBindFailed(status) }
    }
}
