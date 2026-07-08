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
}
