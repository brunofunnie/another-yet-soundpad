import XCTest
@testable import Soundboard

/// Covers the library-on-disk core: import-move semantics, duplicates
/// (shared file, independent trim), delete/trash, scan add+prune, and
/// directory-derived groups. See task-1-brief.md for the scenario list.
@MainActor
final class LibraryScanTests: XCTestCase {
    var catalogDirectory: URL!
    var libraryFolder: URL!
    private var scratchDirs: [URL] = []

    override func setUp() async throws {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("LibraryScanTests-\(UUID().uuidString)", isDirectory: true)
        catalogDirectory = base.appendingPathComponent("Catalog", isDirectory: true)
        libraryFolder = base.appendingPathComponent("Library", isDirectory: true)
        // SoundStore.init no longer creates the library folder (a vanished
        // folder must stay detectably missing) — tests create it up front.
        try FileManager.default.createDirectory(at: libraryFolder, withIntermediateDirectories: true)
        scratchDirs = [base]
    }

    override func tearDown() async throws {
        for dir in scratchDirs { try? FileManager.default.removeItem(at: dir) }
    }

    private func makeStore() throws -> SoundStore {
        try SoundStore(catalogDirectory: catalogDirectory, libraryFolder: libraryFolder)
    }

    /// A WAV file living OUTSIDE the library folder, as if freshly downloaded.
    private func externalWAV(named name: String = "clip.wav") throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("LibraryScanTests-src-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        scratchDirs.append(dir)
        let url = dir.appendingPathComponent(name)
        try TestAudioFile.makeSineWAV(at: url)
        return url
    }

    // MARK: - Import: move semantics

    func testImportMovesFileIntoLibraryAndSetsRelativePath() throws {
        let store = try makeStore()
        let source = try externalWAV(named: "clip.wav")

        let sound = try store.importSound(from: source, toGroup: nil)

        XCTAssertEqual(sound.relativePath, "clip.wav")
        XCTAssertFalse(FileManager.default.fileExists(atPath: source.path),
                        "import must MOVE the source file, not copy it")
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.fileURL(for: sound).path))
    }

    func testImportCollisionGetsNumberedSuffix() throws {
        let store = try makeStore()
        _ = try store.importSound(from: try externalWAV(named: "clip.wav"), toGroup: nil)

        let second = try store.importSound(from: try externalWAV(named: "clip.wav"), toGroup: nil)

        XCTAssertEqual(second.relativePath, "clip-2.wav")
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.fileURL(for: second).path))
    }

    func testImportOfFileAlreadyInLibraryRootReferencesInPlace() throws {
        let store = try makeStore()
        let inPlace = libraryFolder.appendingPathComponent("existing.wav")
        try TestAudioFile.makeSineWAV(at: inPlace)

        let sound = try store.importSound(from: inPlace, toGroup: nil)

        XCTAssertEqual(sound.relativePath, "existing.wav")
        XCTAssertTrue(FileManager.default.fileExists(atPath: inPlace.path),
                       "in-place import must not move the file")
    }

    func testImportToGroupMovesFileIntoGroupFolder() throws {
        let store = try makeStore()
        let source = try externalWAV(named: "sting.wav")

        let sound = try store.importSound(from: source, toGroup: "Stings")

        XCTAssertEqual(sound.relativePath, "Stings/sting.wav")
        XCTAssertFalse(FileManager.default.fileExists(atPath: source.path),
                        "import to group must MOVE the source file")
        XCTAssertTrue(FileManager.default.fileExists(
            atPath: libraryFolder.appendingPathComponent("Stings/sting.wav").path))
        XCTAssertEqual(store.groups.map(\.name), ["Stings"])
    }

    /// In-place references only hold within the ≤1-slash relativePath
    /// invariant. A file nested 2+ levels under the library folder must be
    /// MOVED to the destination instead of referenced where it is.
    func testImportOfDeeplyNestedLibraryFileMovesInsteadOfReferencing() throws {
        let store = try makeStore()
        let deepDir = libraryFolder.appendingPathComponent("a/b", isDirectory: true)
        try FileManager.default.createDirectory(at: deepDir, withIntermediateDirectories: true)
        let deepFile = deepDir.appendingPathComponent("deep.wav")
        try TestAudioFile.makeSineWAV(at: deepFile)

        let sound = try store.importSound(from: deepFile, toGroup: nil)

        XCTAssertEqual(sound.relativePath, "deep.wav")
        XCTAssertFalse(FileManager.default.fileExists(atPath: deepFile.path),
                        "too-deep file must be physically moved out")
        XCTAssertTrue(FileManager.default.fileExists(
            atPath: libraryFolder.appendingPathComponent("deep.wav").path))
    }

    func testImportOfFileAlreadyInLibrarySubfolderIncludesGroupInRelativePath() throws {
        let store = try makeStore()
        let groupDir = libraryFolder.appendingPathComponent("Ambience", isDirectory: true)
        try FileManager.default.createDirectory(at: groupDir, withIntermediateDirectories: true)
        let inPlace = groupDir.appendingPathComponent("rain.wav")
        try TestAudioFile.makeSineWAV(at: inPlace)

        let sound = try store.importSound(from: inPlace, toGroup: nil)

        XCTAssertEqual(sound.relativePath, "Ambience/rain.wav")
        XCTAssertTrue(FileManager.default.fileExists(atPath: inPlace.path))
    }

    // MARK: - Duplicate

    func testDuplicateSharesPathWithIndependentTrim() throws {
        let store = try makeStore()
        var original = try store.importSound(from: try externalWAV(), toGroup: nil)
        original.trimStart = 0.1
        original.trimEnd = 0.5
        try store.update(original)

        let dup = try store.duplicate(original)

        XCTAssertEqual(dup.name, "\(original.name) 2")
        XCTAssertEqual(dup.relativePath, original.relativePath)
        XCTAssertEqual(dup.trimStart, 0.1)
        XCTAssertEqual(dup.trimEnd, 0.5)
        XCTAssertNotEqual(dup.id, original.id)

        var editedDup = dup
        editedDup.trimStart = 0.2
        try store.update(editedDup)
        let reloadedOriginal = store.sounds.first { $0.id == original.id }!
        XCTAssertEqual(reloadedOriginal.trimStart, 0.1, "trims must be independent per entry")
    }

    func testDuplicateNameSuffixSkipsToFirstFree() throws {
        let store = try makeStore()
        let original = try store.importSound(from: try externalWAV(), toGroup: nil)
        let second = try store.duplicate(original) // "clip 2"
        _ = try store.duplicate(original) // should become "clip 3" since "clip 2" is taken

        try store.delete(second) // free up "clip 2" again — new one should still pick "clip 3", not reuse

        let names = Set(store.sounds.map(\.name))
        XCTAssertTrue(names.contains("clip 3"))
    }

    /// The " 2"/" 3"… suffix search must only look at entries sharing the
    /// SAME relativePath as the sound being duplicated — a same-named sound
    /// backed by a different file must not steal the slot.
    func testDuplicateNameSuffixScopedToSharedPathOnly() throws {
        let store = try makeStore()
        let original = try store.importSound(from: try externalWAV(named: "clip.wav"), toGroup: nil)
        var decoy = try store.importSound(from: try externalWAV(named: "other.wav"), toGroup: nil)
        decoy.name = "clip 2" // same display name as the eventual duplicate, different file
        try store.update(decoy)

        let dup = try store.duplicate(original)

        XCTAssertEqual(dup.name, "clip 2",
                        "the free name search must be scoped to clip.wav's own sharers, ignoring other.wav's entry")
        XCTAssertEqual(dup.relativePath, original.relativePath)
    }

    /// I2: duplicate's hotkey was dead until relaunch because `duplicate()`
    /// never fired `onImport` — KeyboardShortcuts' recorder is wired up by
    /// AppState's `onImport` hook, so a duplicate with no fired hook has
    /// nowhere for a hotkey binding to attach until the next launch re-scans.
    func testDuplicateFiresOnImportWithTheNewEntry() throws {
        let store = try makeStore()
        let original = try store.importSound(from: try externalWAV(), toGroup: nil)
        var imported: [Sound] = []
        store.onImport = { imported.append($0) }

        let dup = try store.duplicate(original)

        XCTAssertEqual(imported.map(\.id), [dup.id])
    }

    // MARK: - Delete

    func testDeleteWithDuplicateLeavesFileInPlace() throws {
        let store = try makeStore()
        let original = try store.importSound(from: try externalWAV(), toGroup: nil)
        let dup = try store.duplicate(original)

        try store.delete(original)

        XCTAssertTrue(FileManager.default.fileExists(atPath: store.fileURL(for: dup).path),
                       "file must survive while another entry still shares its path")
        XCTAssertEqual(store.sounds.map(\.id), [dup.id])
    }

    func testDeleteLastEntryRemovesFileFromLibrary() throws {
        let store = try makeStore()
        let sound = try store.importSound(from: try externalWAV(), toGroup: nil)
        let fileURL = store.fileURL(for: sound)

        try store.delete(sound)

        XCTAssertFalse(FileManager.default.fileExists(atPath: fileURL.path),
                        "last-sharer delete must remove the file from the library folder")
        XCTAssertTrue(store.sounds.isEmpty)
    }

    // MARK: - Scan

    func testScanAddsFilesDroppedInLibraryAndFiresOnImport() throws {
        let store = try makeStore()
        var imported: [Sound] = []
        store.onImport = { imported.append($0) }
        try TestAudioFile.makeSineWAV(at: libraryFolder.appendingPathComponent("manual.wav"))

        let result = try store.scan()

        XCTAssertEqual(result.added, 1)
        XCTAssertEqual(result.pruned, 0)
        XCTAssertTrue(store.sounds.contains { $0.relativePath == "manual.wav" })
        XCTAssertEqual(imported.map(\.relativePath), ["manual.wav"])
    }

    func testScanPrunesMissingFilesAndFiresOnDelete() throws {
        let store = try makeStore()
        let sound = try store.importSound(from: try externalWAV(), toGroup: nil)
        var deleted: [Sound] = []
        store.onDelete = { deleted.append($0) }
        try FileManager.default.removeItem(at: store.fileURL(for: sound))

        let result = try store.scan()

        XCTAssertEqual(result.added, 0)
        XCTAssertEqual(result.pruned, 1)
        XCTAssertTrue(store.sounds.isEmpty)
        XCTAssertEqual(deleted.map(\.id), [sound.id])
    }

    /// A missing library folder (deleted, unmounted external drive) must
    /// make scan() THROW, never prune — otherwise an unmounted drive would
    /// wipe the entire catalog.
    func testScanMissingLibraryFolderThrowsWithoutPruning() throws {
        let store = try makeStore()
        let sound = try store.importSound(from: try externalWAV(), toGroup: nil)
        var deleted: [Sound] = []
        store.onDelete = { deleted.append($0) }
        try FileManager.default.removeItem(at: libraryFolder)

        XCTAssertThrowsError(try store.scan()) { error in
            guard case SoundStoreError.libraryFolderMissing = error else {
                return XCTFail("expected .libraryFolderMissing, got \(error)")
            }
        }
        XCTAssertEqual(store.sounds.map(\.id), [sound.id],
                        "a missing folder must never wipe the catalog")
        XCTAssertTrue(deleted.isEmpty, "no onDelete may fire for a missing folder")
    }

    /// Groups derive from the filesystem, so a Finder-side folder change
    /// with NO catalog impact (empty folder added/removed) must still be
    /// picked up by Rescan.
    func testScanRefreshesGroupsEvenWhenCatalogUnchanged() throws {
        let store = try makeStore()
        XCTAssertTrue(store.groups.isEmpty)
        try FileManager.default.createDirectory(
            at: libraryFolder.appendingPathComponent("NewPad", isDirectory: true),
            withIntermediateDirectories: true)

        let result = try store.scan()

        XCTAssertEqual(result.added, 0)
        XCTAssertEqual(result.pruned, 0)
        XCTAssertEqual(store.groups.map(\.name), ["NewPad"])
    }

    // MARK: - Groups from subdirectories

    func testGroupsListedAlphabeticallyIgnoringHidden() throws {
        try FileManager.default.createDirectory(at: libraryFolder, withIntermediateDirectories: true)
        for name in ["Charlie", "Alpha", "Bravo", ".Hidden"] {
            try FileManager.default.createDirectory(
                at: libraryFolder.appendingPathComponent(name, isDirectory: true),
                withIntermediateDirectories: true)
        }

        let store = try makeStore()

        XCTAssertEqual(store.groups.map(\.name), ["Alpha", "Bravo", "Charlie"])
    }

    func testEmptyGroupFolderIsAValidEmptyPad() throws {
        try FileManager.default.createDirectory(at: libraryFolder, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(
            at: libraryFolder.appendingPathComponent("Empty", isDirectory: true),
            withIntermediateDirectories: true)

        let store = try makeStore()

        XCTAssertEqual(store.groups.map(\.name), ["Empty"])
        XCTAssertTrue(store.sounds(in: store.groups[0]).isEmpty)
    }
}
