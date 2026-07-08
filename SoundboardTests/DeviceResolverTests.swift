import XCTest
import CoreAudio
@testable import Soundboard

final class DeviceResolverTests: XCTestCase {
    let mic = AudioDevice(id: 10, uid: "mic-uid", name: "MacBook Pro Microphone", hasInput: true, hasOutput: false)
    let usbMic = AudioDevice(id: 11, uid: "usb-uid", name: "USB Mic", hasInput: true, hasOutput: false)
    let phones = AudioDevice(id: 20, uid: "phones-uid", name: "External Headphones", hasInput: false, hasOutput: true)
    let speakers = AudioDevice(id: 21, uid: "spk-uid", name: "MacBook Pro Speakers", hasInput: false, hasOutput: true)
    let blackHole = AudioDevice(id: 30, uid: "bh-uid", name: "BlackHole 2ch", hasInput: true, hasOutput: true)
    let teamsAudio = AudioDevice(id: 40, uid: "teams-uid", name: "Teams Audio", hasInput: true, hasOutput: true)

    func testPreferredUIDsWin() {
        let s = DeviceResolver.resolve(
            devices: [mic, usbMic, phones, speakers, blackHole],
            preferredInputUID: "usb-uid", preferredMonitorUID: "spk-uid", preferredVirtualMicUID: nil,
            defaultInputID: 10, defaultOutputID: 20)
        XCTAssertEqual(s.input?.uid, "usb-uid")
        XCTAssertEqual(s.monitorOutput?.uid, "spk-uid")
        XCTAssertEqual(s.virtualMic?.uid, "bh-uid")
    }

    func testFallsBackToSystemDefaults() {
        let s = DeviceResolver.resolve(
            devices: [mic, usbMic, phones, speakers, blackHole],
            preferredInputUID: "gone-uid", preferredMonitorUID: nil, preferredVirtualMicUID: nil,
            defaultInputID: 10, defaultOutputID: 21)
        XCTAssertEqual(s.input?.uid, "mic-uid")
        XCTAssertEqual(s.monitorOutput?.uid, "spk-uid")
    }

    func testFallsBackToFirstEligibleWhenNoDefaults() {
        let s = DeviceResolver.resolve(
            devices: [mic, phones, blackHole],
            preferredInputUID: nil, preferredMonitorUID: nil, preferredVirtualMicUID: nil,
            defaultInputID: nil, defaultOutputID: nil)
        XCTAssertEqual(s.input?.uid, "mic-uid")
        XCTAssertEqual(s.monitorOutput?.uid, "phones-uid")
    }

    func testBlackHoleNeverSelectedAsInputOrMonitor() {
        let s = DeviceResolver.resolve(
            devices: [blackHole],
            preferredInputUID: "bh-uid", preferredMonitorUID: "bh-uid", preferredVirtualMicUID: nil,
            defaultInputID: 30, defaultOutputID: 30)
        XCTAssertNil(s.input)
        XCTAssertNil(s.monitorOutput)
        XCTAssertEqual(s.virtualMic?.uid, "bh-uid")
    }

    func testMissingBlackHole() {
        let s = DeviceResolver.resolve(
            devices: [mic, phones],
            preferredInputUID: nil, preferredMonitorUID: nil, preferredVirtualMicUID: nil,
            defaultInputID: 10, defaultOutputID: 20)
        XCTAssertNil(s.virtualMic)
        XCTAssertNotNil(s.input)
    }

    func testPreferredVirtualMicWinsOverBlackHole() {
        let s = DeviceResolver.resolve(
            devices: [mic, phones, blackHole, teamsAudio],
            preferredInputUID: nil, preferredMonitorUID: nil, preferredVirtualMicUID: "teams-uid",
            defaultInputID: nil, defaultOutputID: nil)
        XCTAssertEqual(s.virtualMic?.uid, "teams-uid")
    }

    func testPreferredVirtualMicMissingFallsBackToBlackHole() {
        let s = DeviceResolver.resolve(
            devices: [mic, phones, blackHole, teamsAudio],
            preferredInputUID: nil, preferredMonitorUID: nil, preferredVirtualMicUID: "missing-uid",
            defaultInputID: nil, defaultOutputID: nil)
        XCTAssertEqual(s.virtualMic?.uid, "bh-uid")
    }

    func testResolvedVirtualMicExcludedFromInputAndMonitorPools() {
        let s = DeviceResolver.resolve(
            devices: [mic, phones, teamsAudio],
            preferredInputUID: "teams-uid", preferredMonitorUID: "teams-uid", preferredVirtualMicUID: "teams-uid",
            defaultInputID: nil, defaultOutputID: nil)
        XCTAssertEqual(s.virtualMic?.uid, "teams-uid")
        XCTAssertEqual(s.input?.uid, "mic-uid")
        XCTAssertEqual(s.monitorOutput?.uid, "phones-uid")
    }
}
