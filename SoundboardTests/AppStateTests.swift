import XCTest
import Combine
@testable import Soundboard

@MainActor
final class AppStateTests: XCTestCase {
    /// SoundStore.init no longer creates the library folder (a vanished
    /// folder must stay detectably missing) — mirror production's first-run
    /// mkdir by creating storeRoot/Library before constructing AppState.
    private func makeAppState(root: URL) throws -> AppState {
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent("Library", isDirectory: true),
            withIntermediateDirectories: true)
        return AppState(storeRoot: root)
    }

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
        let appState = try makeAppState(root: root)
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
        let appState = try makeAppState(root: root)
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

    func testRescanLibraryReportsAddedAndPrunedCounts() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("AppStateTests-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        let appState = try makeAppState(root: root)

        let dropped = appState.store.libraryFolder.appendingPathComponent("dropped-\(UUID().uuidString).wav")
        try TestAudioFile.makeSineWAV(at: dropped)

        appState.rescanLibrary()

        XCTAssertEqual(appState.toast, "Rescan: 1 added, 0 removed")
        XCTAssertFalse(appState.libraryFolderMissing)
    }

    /// M4: a rescan failure that ISN'T a missing library folder (e.g.
    /// persist failing for some other reason) must surface as an explicit
    /// failure toast, not the misleadingly successful-looking
    /// "0 added, 0 removed". Forces the generic-catch branch via the
    /// `legacyMigrationPending` test seam (see SoundStore) rather than
    /// engineering a real I/O failure.
    func testRescanLibraryGenericFailureShowsFailedToast() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("AppStateTests-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        let appState = try makeAppState(root: root)
        let dropped = appState.store.libraryFolder.appendingPathComponent("dropped-\(UUID().uuidString).wav")
        try TestAudioFile.makeSineWAV(at: dropped)
        appState.store.legacyMigrationPending = true

        appState.rescanLibrary()

        XCTAssertEqual(appState.toast, "Rescan failed.")
    }

    func testLibraryFolderMissingDetectedForNonexistentPath() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("AppStateTests-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        let appState = try makeAppState(root: root)
        XCTAssertFalse(appState.libraryFolderMissing, "folder exists right after construction")

        try FileManager.default.removeItem(at: appState.store.libraryFolder)
        appState.rescanLibrary()

        XCTAssertTrue(appState.libraryFolderMissing)
        XCTAssertEqual(appState.toast, "Library folder missing",
                        "missing-folder rescan must not report add/prune counts")
    }

    func testCreateMissingLibraryFolderRecreatesAndClearsFlag() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("AppStateTests-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        let appState = try makeAppState(root: root)
        let libraryFolder = appState.store.libraryFolder
        try FileManager.default.removeItem(at: libraryFolder)
        appState.rescanLibrary()
        XCTAssertTrue(appState.libraryFolderMissing)

        appState.createMissingLibraryFolder()

        XCTAssertFalse(appState.libraryFolderMissing)
        var isDirectory: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: libraryFolder.path, isDirectory: &isDirectory)
        XCTAssertTrue(exists && isDirectory.boolValue)
    }
}
