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
        // Unique UID so the test never collides with the host app's own aggregate.
        guard let agg = AggregateDevice.create(
            micUID: mic.uid, blackHoleUID: blackHole.uid,
            aggregateUID: "com.funnietech.soundboard.mixer-aggregate.test-\(UUID().uuidString)") else {
            return XCTFail("aggregate creation failed")
        }
        XCTAssertNotEqual(agg, 0)
        AggregateDevice.destroy(agg)
    }
}
