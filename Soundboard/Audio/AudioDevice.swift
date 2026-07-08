import CoreAudio

struct AudioDevice: Identifiable, Equatable {
    let id: AudioDeviceID
    let uid: String
    let name: String
    let hasInput: Bool
    let hasOutput: Bool

    var isBlackHole: Bool { name.hasPrefix("BlackHole") }

    /// Selectable mic inputs. BlackHole excluded to prevent feedback loops.
    static func inputs(from devices: [AudioDevice]) -> [AudioDevice] {
        devices.filter { $0.hasInput && !$0.isBlackHole }
    }

    /// Selectable monitor outputs. BlackHole excluded to prevent feedback loops.
    static func outputs(from devices: [AudioDevice]) -> [AudioDevice] {
        devices.filter { $0.hasOutput && !$0.isBlackHole }
    }

    static func blackHole(in devices: [AudioDevice]) -> AudioDevice? {
        devices.first { $0.isBlackHole && $0.hasOutput }
    }

    /// Devices shaped like a loopback driver (writable output + readable input)
    /// — candidates for the virtual-mic role.
    static func virtualMicCandidates(in devices: [AudioDevice]) -> [AudioDevice] {
        devices.filter { $0.hasInput && $0.hasOutput }
    }
}
