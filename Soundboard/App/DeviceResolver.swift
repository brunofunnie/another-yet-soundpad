import CoreAudio

struct AudioSelection: Equatable {
    var input: AudioDevice?
    var monitorOutput: AudioDevice?
    var blackHole: AudioDevice?
}

enum DeviceResolver {
    /// Preference order: stored UID -> system default -> first eligible device.
    /// BlackHole is never eligible as input or monitor.
    static func resolve(
        devices: [AudioDevice],
        preferredInputUID: String?,
        preferredMonitorUID: String?,
        defaultInputID: AudioDeviceID?,
        defaultOutputID: AudioDeviceID?
    ) -> AudioSelection {
        let inputs = AudioDevice.inputs(from: devices)
        let outputs = AudioDevice.outputs(from: devices)
        let input = inputs.first { $0.uid == preferredInputUID }
            ?? inputs.first { $0.id == defaultInputID }
            ?? inputs.first
        let monitor = outputs.first { $0.uid == preferredMonitorUID }
            ?? outputs.first { $0.id == defaultOutputID }
            ?? outputs.first
        return AudioSelection(input: input, monitorOutput: monitor,
                              blackHole: AudioDevice.blackHole(in: devices))
    }
}
