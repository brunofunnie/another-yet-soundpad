import XCTest
import CoreAudio
@testable import Soundboard

final class AudioDeviceTests: XCTestCase {
    func device(_ name: String, id: AudioDeviceID = 1, input: Bool, output: Bool) -> AudioDevice {
        AudioDevice(id: id, uid: "uid-\(name)", name: name, hasInput: input, hasOutput: output)
    }

    func testInputsExcludeOutputOnlyAndBlackHole() {
        let all = [
            device("MacBook Pro Microphone", input: true, output: false),
            device("BlackHole 2ch", input: true, output: true),
            device("External Headphones", input: false, output: true),
        ]
        XCTAssertEqual(AudioDevice.inputs(from: all).map(\.name), ["MacBook Pro Microphone"])
    }

    func testOutputsExcludeInputOnlyAndBlackHole() {
        let all = [
            device("MacBook Pro Microphone", input: true, output: false),
            device("BlackHole 2ch", input: true, output: true),
            device("External Headphones", input: false, output: true),
        ]
        XCTAssertEqual(AudioDevice.outputs(from: all).map(\.name), ["External Headphones"])
    }

    func testBlackHoleDetectedByNamePrefixWithOutput() {
        let all = [
            device("BlackHole 16ch", input: true, output: true),
            device("External Headphones", input: false, output: true),
        ]
        XCTAssertEqual(AudioDevice.blackHole(in: all)?.name, "BlackHole 16ch")
    }

    func testNoBlackHoleReturnsNil() {
        let all = [device("External Headphones", input: false, output: true)]
        XCTAssertNil(AudioDevice.blackHole(in: all))
    }

    func testVirtualMicCandidatesIncludesOnlyInputAndOutputDevices() {
        let all = [
            device("MacBook Pro Microphone", input: true, output: false),
            device("BlackHole 2ch", input: true, output: true),
            device("Teams Audio", input: true, output: true),
            device("External Headphones", input: false, output: true),
        ]
        XCTAssertEqual(AudioDevice.virtualMicCandidates(in: all).map(\.name), ["BlackHole 2ch", "Teams Audio"])
    }

    func testRealEnumerationFindsAtLeastOneDevice() {
        // Every Mac has at least the built-in speaker/mic.
        XCTAssertFalse(AudioDeviceManager.allDevices().isEmpty)
    }
}
