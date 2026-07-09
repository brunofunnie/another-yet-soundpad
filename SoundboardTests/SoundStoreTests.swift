import XCTest
@testable import Soundboard

@MainActor
final class SoundStoreTests: XCTestCase {
    var catalogDirectory: URL!
    var libraryFolder: URL!
    var sourceWAV: URL!

    override func setUp() async throws {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("SoundStoreTests-\(UUID().uuidString)", isDirectory: true)
        catalogDirectory = base.appendingPathComponent("Catalog", isDirectory: true)
        libraryFolder = base.appendingPathComponent("Library", isDirectory: true)
        // SoundStore.init no longer creates the library folder (a vanished
        // folder must stay detectably missing) — tests create it up front.
        try FileManager.default.createDirectory(at: libraryFolder, withIntermediateDirectories: true)
        sourceWAV = FileManager.default.temporaryDirectory
            .appendingPathComponent("src-\(UUID().uuidString).wav")
        try TestAudioFile.makeSineWAV(at: sourceWAV)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: catalogDirectory.deletingLastPathComponent())
        try? FileManager.default.removeItem(at: sourceWAV)
    }

    private func makeStore() throws -> SoundStore {
        try SoundStore(catalogDirectory: catalogDirectory, libraryFolder: libraryFolder)
    }

    func testImportMovesFileAndAppendsSound() throws {
        let store = try makeStore()
        let sound = try store.importSound(from: sourceWAV, toGroup: nil)
        XCTAssertEqual(store.sounds.count, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.fileURL(for: sound).path))
        XCTAssertEqual(sound.gain, 1.0)
        XCTAssertNil(sound.trimStart)
    }

    func testImportDuplicateNameGetsUniqueRelativePath() throws {
        let store = try makeStore()
        let a = try store.importSound(from: sourceWAV, toGroup: nil)
        let secondSource = FileManager.default.temporaryDirectory
            .appendingPathComponent("src2-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: secondSource, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: secondSource) }
        let secondWAV = secondSource.appendingPathComponent(sourceWAV.lastPathComponent)
        try TestAudioFile.makeSineWAV(at: secondWAV)

        let b = try store.importSound(from: secondWAV, toGroup: nil)
        XCTAssertNotEqual(a.relativePath, b.relativePath)
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.fileURL(for: b).path))
    }

    func testImportRejectsNonAudioFile() throws {
        let junk = FileManager.default.temporaryDirectory
            .appendingPathComponent("junk-\(UUID().uuidString).wav")
        try Data("not audio".utf8).write(to: junk)
        defer { try? FileManager.default.removeItem(at: junk) }
        let store = try makeStore()
        XCTAssertThrowsError(try store.importSound(from: junk, toGroup: nil))
        XCTAssertEqual(store.sounds.count, 0)
    }

    func testPersistenceRoundTrip() throws {
        var imported: Sound!
        do {
            let store = try makeStore()
            imported = try store.importSound(from: sourceWAV, toGroup: nil)
            var edited = imported!
            edited.trimStart = 0.25
            edited.trimEnd = 0.75
            edited.name = "Air horn"
            try store.update(edited)
        }
        let reloaded = try makeStore()
        XCTAssertEqual(reloaded.sounds.count, 1)
        XCTAssertEqual(reloaded.sounds[0].name, "Air horn")
        XCTAssertEqual(reloaded.sounds[0].trimStart, 0.25)
        XCTAssertEqual(reloaded.sounds[0].id, imported.id)
    }

    func testUpdateUnknownSoundThrowsSoundNotFound() throws {
        let store = try makeStore()
        let ghost = Sound(id: UUID(), name: "Ghost", relativePath: "ghost.wav")
        XCTAssertThrowsError(try store.update(ghost)) { error in
            XCTAssertEqual(error as? SoundStoreError, .soundNotFound)
        }
        XCTAssertEqual(store.sounds.count, 0)
    }

    func testDeleteRemovesSoundAndFile() throws {
        let store = try makeStore()
        let sound = try store.importSound(from: sourceWAV, toGroup: nil)
        let url = store.fileURL(for: sound)
        try store.delete(sound)
        XCTAssertTrue(store.sounds.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    func testDeleteFiresOnDeleteOnceAfterSuccess() throws {
        let store = try makeStore()
        let sound = try store.importSound(from: sourceWAV, toGroup: nil)
        var deleted: [Sound] = []
        store.onDelete = { deleted.append($0) }
        try store.delete(sound)
        XCTAssertEqual(deleted.map(\.id), [sound.id])
    }

    func testDeleteUnknownSoundDoesNotFireOnDelete() throws {
        let store = try makeStore()
        var fired = false
        store.onDelete = { _ in fired = true }
        let ghost = Sound(id: UUID(), name: "ghost", relativePath: "ghost.wav")
        try store.delete(ghost)
        XCTAssertFalse(fired)
    }

    // MARK: - Decode chain: quarantine + defaults

    func testCorruptCatalogRecoversEmptyAndRenamesFileAside() throws {
        try FileManager.default.createDirectory(at: catalogDirectory, withIntermediateDirectories: true)
        try Data("{definitely not json".utf8).write(to: catalogDirectory.appendingPathComponent("library.json"))
        let store = try makeStore()
        XCTAssertTrue(store.sounds.isEmpty)
        let names = try FileManager.default.contentsOfDirectory(atPath: catalogDirectory.path)
        XCTAssertTrue(names.contains { $0.hasPrefix("library.json.corrupt-") })
        XCTAssertFalse(names.contains("library.json"))
    }

    func testDecodeMissingGainDefaultsToOne() throws {
        try FileManager.default.createDirectory(at: catalogDirectory, withIntermediateDirectories: true)
        let json = #"""
        {"version":3,"sounds":[{"id":"00000000-0000-0000-0000-000000000001","name":"x","relativePath":"x.wav"}]}
        """#
        try Data(json.utf8).write(to: catalogDirectory.appendingPathComponent("library.json"))
        let store = try makeStore()
        XCTAssertEqual(store.sounds.count, 1)
        XCTAssertEqual(store.sounds[0].gain, 1.0)
        XCTAssertNil(store.sounds[0].trimStart)
    }

    /// Task 3 migrates legacy (v1/v2) catalogs in place rather than adopting
    /// them empty — see MigrationTests.swift for the full move/sanitize/
    /// preserve-ids coverage. Here the sound's backing file was never
    /// created, so migration drops the entry (logged) but still succeeds:
    /// the catalog is rewritten as an empty v3 library, not left untouched.
    // MARK: - Persist guard while a migration failure is pending (I4)

    /// A real mid-migration crash (killed after some files moved, before
    /// persisting v3) isn't reproducible portably in a unit test — instead
    /// this exercises the guard directly via the `legacyMigrationPending`
    /// test seam (see its doc comment on SoundStore). While set, every
    /// mutator's `persist(...)` call must fail cleanly rather than
    /// overwrite the legacy catalog file left in place for the next
    /// launch's migration retry.
    func testPersistGuardBlocksWritesWhileMigrationPending() throws {
        let store = try makeStore()
        try FileManager.default.createDirectory(at: catalogDirectory, withIntermediateDirectories: true)
        let legacyJSON = #"[{"id":"00000000-0000-0000-0000-000000000001","name":"old","fileName":"old.wav"}]"#
        let catalogURL = catalogDirectory.appendingPathComponent("library.json")
        try Data(legacyJSON.utf8).write(to: catalogURL)
        store.legacyMigrationPending = true

        XCTAssertThrowsError(try store.importSound(from: sourceWAV, toGroup: nil)) { error in
            XCTAssertEqual(error as? SoundStoreError, .migrationPending)
        }

        let bytes = try Data(contentsOf: catalogURL)
        XCTAssertEqual(String(data: bytes, encoding: .utf8), legacyJSON,
                        "the legacy-shaped catalog file must stay byte-identical while migration is pending")
        XCTAssertTrue(store.sounds.isEmpty, "guarded persist must not mutate in-memory state either")
    }

    // MARK: - Durations (Feature 2)

    func testRefreshDurationsPopulatesForImportedWAV() async throws {
        let store = try makeStore()
        let sound = try store.importSound(from: sourceWAV, toGroup: nil)
        await store.refreshDurationsAndWait()
        let duration = try XCTUnwrap(store.durations[sound.relativePath])
        XCTAssertEqual(duration, 1.0, accuracy: 0.02, "sourceWAV is a 1s test sine wave")
    }

    func testRefreshDurationsDropsStaleKeyAfterDelete() async throws {
        let store = try makeStore()
        let sound = try store.importSound(from: sourceWAV, toGroup: nil)
        await store.refreshDurationsAndWait()
        XCTAssertNotNil(store.durations[sound.relativePath])

        try store.delete(sound)
        await store.refreshDurationsAndWait()
        XCTAssertNil(store.durations[sound.relativePath])
    }

    /// Reentrancy guard: two refreshes overlapping across the detached-read
    /// await must not clobber each other's merges. The first refresh is
    /// started while only A is imported (yield lets it reach its detached
    /// read and suspend with A as its only missing key), then B is imported
    /// and a second refresh runs — with a snapshot-assign implementation the
    /// first refresh's landing could wipe B's entry (or vice versa); the
    /// merge-into-current fix keeps both regardless of completion order.
    func testOverlappingRefreshesKeepBothDurations() async throws {
        let store = try makeStore()
        let a = try store.importSound(from: sourceWAV, toGroup: nil)

        let first = Task { await store.refreshDurationsAndWait() }
        await Task.yield() // let `first` reach its detached read and suspend

        let secondWAV = FileManager.default.temporaryDirectory
            .appendingPathComponent("src-overlap-\(UUID().uuidString).wav")
        try TestAudioFile.makeSineWAV(at: secondWAV)
        defer { try? FileManager.default.removeItem(at: secondWAV) }
        let b = try store.importSound(from: secondWAV, toGroup: nil)

        async let overlapping = store.refreshDurationsAndWait()
        _ = await first.value
        _ = await overlapping

        XCTAssertNotNil(store.durations[a.relativePath],
                        "first refresh's merge must survive the overlapping one")
        XCTAssertNotNil(store.durations[b.relativePath],
                        "second refresh's merge must survive the overlapping one")
    }

    func testLegacyCatalogWithMissingSourceFileMigratesToEmptyV3() throws {
        try FileManager.default.createDirectory(at: catalogDirectory, withIntermediateDirectories: true)
        let legacyJSON = #"[{"id":"00000000-0000-0000-0000-000000000001","name":"old","fileName":"old.wav"}]"#
        let catalogURL = catalogDirectory.appendingPathComponent("library.json")
        try Data(legacyJSON.utf8).write(to: catalogURL)

        let store = try makeStore()

        XCTAssertTrue(store.sounds.isEmpty, "missing source file means the entry is dropped, not adopted")
        let rewritten = try Data(contentsOf: catalogURL)
        XCTAssertNotEqual(String(data: rewritten, encoding: .utf8), legacyJSON,
                           "migration persists v3, replacing the legacy file")
    }
}
