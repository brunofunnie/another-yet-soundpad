import CoreAudio

/// A private (hidden from pickers) aggregate device fusing the selected mic
/// and BlackHole so one AVAudioEngine can read the mic and write BlackHole —
/// binding an engine's input and output to two distinct devices yields no
/// IO cycles on macOS.
enum AggregateDevice {
    static let uid = "com.funnietech.soundboard.mixer-aggregate"

    /// `aggregateUID` must be unique per live aggregate — creating two with the
    /// same UID (e.g. the app's engine plus a test) fails with 'nope'.
    static func create(micUID: String, blackHoleUID: String,
                       aggregateUID: String = AggregateDevice.uid) -> AudioDeviceID? {
        let description: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Soundboard Mixer Router",
            kAudioAggregateDeviceUIDKey: aggregateUID,
            kAudioAggregateDeviceSubDeviceListKey: [
                [kAudioSubDeviceUIDKey: micUID],
                [kAudioSubDeviceUIDKey: blackHoleUID, kAudioSubDeviceDriftCompensationKey: 1],
            ],
            kAudioAggregateDeviceMainSubDeviceKey: micUID,
            kAudioAggregateDeviceIsPrivateKey: 1,
        ]
        var deviceID = AudioDeviceID(0)
        let status = AudioHardwareCreateAggregateDevice(description as CFDictionary, &deviceID)
        guard status == noErr, deviceID != 0 else {
            Log.audio.error("aggregate create failed: \(status, privacy: .public)")
            return nil
        }
        return deviceID
    }

    static func destroy(_ deviceID: AudioDeviceID) {
        AudioHardwareDestroyAggregateDevice(deviceID)
    }
}
