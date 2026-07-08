import CoreAudio

struct AudioSelection: Equatable {
    var input: AudioDevice?
    var monitorOutput: AudioDevice?
    var virtualMic: AudioDevice?
}

enum DeviceResolver {
    /// Preference order: stored UID -> system default -> first eligible device.
    /// Virtual mic resolves first (preferred UID among loopback-capable
    /// candidates -> BlackHole -> nil); whichever device it resolves to is
    /// then excluded from the input/monitor pools to prevent feedback loops.
    static func resolve(
        devices: [AudioDevice],
        preferredInputUID: String?,
        preferredMonitorUID: String?,
        preferredVirtualMicUID: String?,
        defaultInputID: AudioDeviceID?,
        defaultOutputID: AudioDeviceID?
    ) -> AudioSelection {
        let virtualMicCandidates = AudioDevice.virtualMicCandidates(in: devices)
        let virtualMic = virtualMicCandidates.first { $0.uid == preferredVirtualMicUID }
            ?? AudioDevice.blackHole(in: devices)

        let inputs = AudioDevice.inputs(from: devices).filter { $0.uid != virtualMic?.uid }
        let outputs = AudioDevice.outputs(from: devices).filter { $0.uid != virtualMic?.uid }
        let input = inputs.first { $0.uid == preferredInputUID }
            ?? inputs.first { $0.id == defaultInputID }
            ?? inputs.first
        let monitor = outputs.first { $0.uid == preferredMonitorUID }
            ?? outputs.first { $0.id == defaultOutputID }
            ?? outputs.first
        return AudioSelection(input: input, monitorOutput: monitor,
                              virtualMic: virtualMic)
    }
}
