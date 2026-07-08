import XCTest
import CoreAudio
@testable import Soundboard

final class AggregateDeviceTests: XCTestCase {
    func testCreateAndDestroyAggregate() throws {
        let devices = AudioDeviceManager.allDevices()
        guard let blackHole = AudioDevice.blackHole(in: devices),
              let mic = AudioDevice.inputs(from: devices).first else {
            throw XCTSkip("BlackHole or mic not present")
        }
        guard let agg = AggregateDevice.create(micUID: mic.uid, blackHoleUID: blackHole.uid) else {
            return XCTFail("aggregate creation failed")
        }
        XCTAssertNotEqual(agg, 0)
        AggregateDevice.destroy(agg)
    }
}
