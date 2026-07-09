import XCTest
@testable import Soundboard

/// Covers v1/v2 → v3 catalog migration (Task 3): the old media dir
/// (`catalogDirectory/Sounds/`) is MOVED file-by-file into the library
/// folder (root, or a sanitized group subfolder), ids/trims/gains/names are
/// preserved, entries with missing source files are dropped, and the old
/// dir is removed once empty. See task-3-brief.md.
@MainActor
final class MigrationTests: XCTestCase {
    var catalogDirectory: URL!
    var libraryFolder: URL!
    var oldSoundsDir: URL!

    private let groupedID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
    private let ungroupedID = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
    private let missingID = UUID(uuidString: "00000000-0000-0000-0000-000000000003")!
    private let groupID = UUID(uuidString: "00000000-0000-0000-0000-000000000010")!

    override func setUp() async throws {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("MigrationTests-\(UUID().uuidString)", isDirectory: true)
        catalogDirectory = base.appendingPathComponent("Catalog", isDirectory: true)
        libraryFolder = base.appendingPathComponent("Library", isDirectory: true)
        oldSoundsDir = catalogDirectory.appendingPathComponent("Sounds", isDirectory: true)
        try FileManager.default.createDirectory(at: oldSoundsDir, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: catalogDirectory.deletingLastPathComponent())
    }

    private func writeCatalog(_ json: String) throws {
        try Data(json.utf8).write(to: catalogDirectory.appendingPathComponent("library.json"))
    }

    private func makeStore() throws -> SoundStore {
        try SoundStore(catalogDirectory: catalogDirectory, libraryFolder: libraryFolder)
    }

    /// Three sounds: one in a group (invalid-char name to exercise sanitize),
    /// one ungrouped, one whose backing file will NOT exist on disk.
    private func v2JSON(groupName: String) -> String {
        """
        {
          "sounds": [
            {"id":"\(groupedID.uuidString)","name":"Boom","fileName":"boom.wav","trimStart":0.1,"trimEnd":0.9,"gain":0.8},
            {"id":"\(ungroupedID.uuidString)","name":"Solo","fileName":"solo.wav"},
            {"id":"\(missingID.uuidString)","name":"Ghost","fileName":"ghost.wav"}
          ],
          "groups": [
            {"id":"\(groupID.uuidString)","name":"\(groupName)","soundIDs":["\(groupedID.uuidString)"]}
          ]
        }
        """
    }

    // MARK: - v2

    func testV2MigrationMovesFilesPreservesIdsTrimsAndSanitizesGroupName() throws {
        try TestAudioFile.makeSineWAV(at: oldSoundsDir.appendingPathComponent("boom.wav"))
        try TestAudioFile.makeSineWAV(at: oldSoundsDir.appendingPathComponent("solo.wav"))
        // "ghost.wav" intentionally NOT created — missing source file.
        try writeCatalog(v2JSON(groupName: "Weird:Group/Name"))

        let store = try makeStore()

        XCTAssertEqual(Set(store.sounds.map(\.id)), Set([groupedID, ungroupedID]),
                        "missing-file entry must be dropped; the other two survive with ids intact")

        let grouped = store.sounds.first { $0.id == groupedID }!
        XCTAssertEqual(grouped.relativePath, "Weird-Group-Name/boom.wav",
                        "\"/\" and \":\" in the legacy group name must be sanitized to \"-\"")
        XCTAssertEqual(grouped.trimStart, 0.1)
        XCTAssertEqual(grouped.trimEnd, 0.9)
        XCTAssertEqual(grouped.gain, 0.8, accuracy: 0.0001)
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.fileURL(for: grouped).path))

        let ungrouped = store.sounds.first { $0.id == ungroupedID }!
        XCTAssertEqual(ungrouped.relativePath, "solo.wav")
        XCTAssertEqual(ungrouped.gain, 1.0, "missing gain must default to 1.0")
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.fileURL(for: ungrouped).path))

        XCTAssertFalse(FileManager.default.fileExists(atPath: oldSoundsDir.path),
                        "old Sounds/ dir must be removed once emptied by migration")
        XCTAssertEqual(store.groups.map(\.name), ["Weird-Group-Name"])
        XCTAssertEqual(store.migrationDroppedSoundIDs, [missingID],
                        "dropped ids must be exposed so orphaned hotkey bindings can be cleaned up")
    }

    /// Crash-resume: if a previous migration run was killed after moving
    /// some files but before persisting, a re-run sees those sources as
    /// missing. It must ADOPT a file already sitting at the intended
    /// destination instead of dropping the entry (and its metadata) forever.
    func testMigrationAdoptsFilesAlreadyMovedToDestination() throws {
        let stingsDir = libraryFolder.appendingPathComponent("Stings", isDirectory: true)
        try FileManager.default.createDirectory(at: stingsDir, withIntermediateDirectories: true)
        try TestAudioFile.makeSineWAV(at: stingsDir.appendingPathComponent("boom.wav"))
        try TestAudioFile.makeSineWAV(at: libraryFolder.appendingPathComponent("solo.wav"))
        // Old Sounds/ dir exists but is EMPTY — as if a prior run moved
        // everything out and was killed before persisting v3.
        try writeCatalog(v2JSON(groupName: "Stings"))

        let store = try makeStore()

        let grouped = store.sounds.first { $0.id == groupedID }
        XCTAssertEqual(grouped?.relativePath, "Stings/boom.wav",
                        "already-moved grouped file must be adopted at its destination, not dropped")
        XCTAssertEqual(grouped?.trimStart, 0.1, "adoption must preserve metadata")
        XCTAssertEqual(grouped?.gain ?? 0, 0.8, accuracy: 0.0001)
        let ungrouped = store.sounds.first { $0.id == ungroupedID }
        XCTAssertEqual(ungrouped?.relativePath, "solo.wav",
                        "already-moved root file must be adopted at its destination")
        XCTAssertEqual(store.migrationDroppedSoundIDs, [missingID],
                        "ghost has neither source nor destination file — still dropped")
    }

    // MARK: - Group name sanitize edge cases

    func testSanitizeStripsInterleavedDotsAndWhitespace() throws {
        try TestAudioFile.makeSineWAV(at: oldSoundsDir.appendingPathComponent("boom.wav"))
        try TestAudioFile.makeSineWAV(at: oldSoundsDir.appendingPathComponent("solo.wav"))
        try writeCatalog(v2JSON(groupName: ". .Foo"))

        let store = try makeStore()

        XCTAssertEqual(store.sounds.first { $0.id == groupedID }?.relativePath, "Foo/boom.wav",
                        "dot-strip and whitespace-trim must interleave until stable — \".Foo\" would be a hidden folder")
    }

    func testSanitizeAllDotsFallsBackToGroup() throws {
        try TestAudioFile.makeSineWAV(at: oldSoundsDir.appendingPathComponent("boom.wav"))
        try TestAudioFile.makeSineWAV(at: oldSoundsDir.appendingPathComponent("solo.wav"))
        try writeCatalog(v2JSON(groupName: "..."))

        let store = try makeStore()

        XCTAssertEqual(store.sounds.first { $0.id == groupedID }?.relativePath, "Group/boom.wav")
    }

    func testV2MigrationPersistsV3CatalogSurvivingReload() throws {
        try TestAudioFile.makeSineWAV(at: oldSoundsDir.appendingPathComponent("boom.wav"))
        try TestAudioFile.makeSineWAV(at: oldSoundsDir.appendingPathComponent("solo.wav"))
        try writeCatalog(v2JSON(groupName: "Stings"))
        _ = try makeStore()

        let reloaded = try makeStore()

        XCTAssertEqual(reloaded.sounds.count, 2)
        XCTAssertTrue(reloaded.sounds.contains { $0.relativePath == "Stings/boom.wav" })
    }

    func testV2MigrationLeavesNonEmptyOldDirInPlace() throws {
        try TestAudioFile.makeSineWAV(at: oldSoundsDir.appendingPathComponent("boom.wav"))
        try TestAudioFile.makeSineWAV(at: oldSoundsDir.appendingPathComponent("solo.wav"))
        // Orphan file not referenced by any catalog entry — dir won't be
        // empty after migration moves the known files out.
        try Data("orphan".utf8).write(to: oldSoundsDir.appendingPathComponent("orphan.txt"))
        try writeCatalog(v2JSON(groupName: "Stings"))

        _ = try makeStore()

        XCTAssertTrue(FileManager.default.fileExists(atPath: oldSoundsDir.path),
                       "a non-empty old dir must be left in place, not force-removed")
    }

    // MARK: - v1

    func testV1BareArrayMigratesAllSoundsUngrouped() throws {
        try TestAudioFile.makeSineWAV(at: oldSoundsDir.appendingPathComponent("clip.wav"))
        let json = """
        [{"id":"\(ungroupedID.uuidString)","name":"Clip","fileName":"clip.wav","trimStart":0.2}]
        """
        try writeCatalog(json)

        let store = try makeStore()

        XCTAssertEqual(store.sounds.count, 1)
        let sound = store.sounds[0]
        XCTAssertEqual(sound.id, ungroupedID)
        XCTAssertEqual(sound.relativePath, "clip.wav")
        XCTAssertEqual(sound.trimStart, 0.2)
        XCTAssertTrue(store.groups.isEmpty, "v1 catalogs have no groups")
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.fileURL(for: sound).path))
    }

    func testV1MigrationWithAllFilesMissingAdoptsEmpty() throws {
        let json = """
        [{"id":"\(ungroupedID.uuidString)","name":"Clip","fileName":"clip.wav"}]
        """
        try writeCatalog(json)

        let store = try makeStore()

        XCTAssertTrue(store.sounds.isEmpty)
    }

    // MARK: - Corrupt (regression: migration branch must not swallow real corruption)

    func testUnparsableJSONStillQuarantines() throws {
        try writeCatalog("{definitely not json")

        let store = try makeStore()

        XCTAssertTrue(store.sounds.isEmpty)
        let names = try FileManager.default.contentsOfDirectory(atPath: catalogDirectory.path)
        XCTAssertTrue(names.contains { $0.hasPrefix("library.json.corrupt-") })
    }

    func testLegacyShapedButUndecodableCatalogQuarantines() throws {
        // Structurally legacy (has a "sounds" key) but entries lack required
        // fields, so neither v2 nor v1 decode succeeds — must still quarantine.
        try writeCatalog(#"{"sounds":[{"name":"no id or file"}]}"#)

        let store = try makeStore()

        XCTAssertTrue(store.sounds.isEmpty)
        let names = try FileManager.default.contentsOfDirectory(atPath: catalogDirectory.path)
        XCTAssertTrue(names.contains { $0.hasPrefix("library.json.corrupt-") })
    }
}
