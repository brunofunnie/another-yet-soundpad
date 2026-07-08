import XCTest
import AVFoundation
@testable import Soundboard

@MainActor
final class MonitorEngineTests: XCTestCase {
    var monitor: MonitorEngine!

    override func setUp() async throws {
        monitor = MonitorEngine()
    }

    override func tearDown() async throws {
        monitor.stopEngine()
        monitor = nil
    }

    func testCanPlayFalseBeforeStart() {
        XCTAssertFalse(monitor.canPlay)
    }

    func testMuteZeroesVolumeAndUnmuteRestoresIt() {
        monitor.setVolume(0.5)
        monitor.isMuted = true
        XCTAssertEqual(monitor.currentOutputVolume, 0.0, accuracy: 0.001)
        monitor.isMuted = false
        XCTAssertEqual(monitor.currentOutputVolume, 0.5, accuracy: 0.001)
    }

    func testMuteBeforeStartPersistsThroughStart() throws {
        guard let out = AudioDeviceManager.defaultOutputID() else { throw XCTSkip("no output device") }
        monitor.setVolume(0.5)
        monitor.isMuted = true
        try monitor.start(outputDevice: out)
        XCTAssertEqual(monitor.currentOutputVolume, 0.0, accuracy: 0.001)
    }

    func testStartStopLifecycle() throws {
        guard let out = AudioDeviceManager.defaultOutputID() else { throw XCTSkip("no output device") }
        try monitor.start(outputDevice: out)
        XCTAssertTrue(monitor.canPlay)
        monitor.stopEngine()
        XCTAssertFalse(monitor.canPlay)
    }

    func testConfigurationChangeNotificationTriggersCallback() {
        let fired = expectation(description: "onConfigurationChange fired")
        monitor.onConfigurationChange = { fired.fulfill() }
        NotificationCenter.default.post(
            name: .AVAudioEngineConfigurationChange,
            object: monitor.configurationChangeNotificationObject)
        wait(for: [fired], timeout: 2.0)
    }
}
