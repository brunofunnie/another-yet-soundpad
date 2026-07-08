import XCTest
import Combine
@testable import Soundboard

@MainActor
final class AppStateTests: XCTestCase {
    func testChildStoreChangesForwardToAppState() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("AppStateTests-\(UUID().uuidString)", isDirectory: true)
        let wav = FileManager.default.temporaryDirectory
            .appendingPathComponent("as-\(UUID().uuidString).wav")
        try TestAudioFile.makeSineWAV(at: wav)
        addTeardownBlock {
            try? FileManager.default.removeItem(at: root)
            try? FileManager.default.removeItem(at: wav)
        }
        let appState = AppState(storeRoot: root)
        var fired = 0
        let cancellable = appState.objectWillChange.sink { fired += 1 }
        try appState.store.importSound(from: wav)
        XCTAssertGreaterThan(fired, 0, "store change must forward to AppState")
        _ = cancellable
    }

    func testDeviceChangeReResolvesSelectionAfterDidSet() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("AppStateTests-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        let appState = AppState(storeRoot: root)
        let mic = AudioDevice(id: 9_990, uid: "test-mic-uid", name: "Test Mic", hasInput: true, hasOutput: false)
        let out = AudioDevice(id: 9_991, uid: "test-out-uid", name: "Test Out", hasInput: false, hasOutput: true)
        let updated = expectation(description: "selection re-resolved from the new device list")
        var cancellable: AnyCancellable?
        cancellable = appState.$selection.dropFirst().sink { selection in
            if selection.input?.uid == "test-mic-uid" {
                updated.fulfill()
                cancellable?.cancel()
            }
        }
        appState.deviceManager.setDevicesForTesting([mic, out])
        wait(for: [updated], timeout: 2.0)
        _ = cancellable
    }
}
