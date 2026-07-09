import XCTest
@testable import Soundboard

/// `SoundGroup` is now a directory fact, not catalog state (see
/// Soundboard/Library/SoundGroup.swift). These tests cover the store-side
/// group operations pulled forward from Task 2 (required for the UI to keep
/// compiling against directory-based groups — see lib-task-1-report.md).
/// Task 2 owns fuller UI-adaptation coverage; treat this as a starting point.
@MainActor
final class SoundGroupTests: XCTestCase {
    var catalogDirectory: URL!
    var libraryFolder: URL!
    var wav: URL!

    override func setUp() async throws {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("SoundGroupTests-\(UUID().uuidString)", isDirectory: true)
        catalogDirectory = base.appendingPathComponent("Catalog", isDirectory: true)
        libraryFolder = base.appendingPathComponent("Library", isDirectory: true)
        // SoundStore.init no longer creates the library folder (a vanished
        // folder must stay detectably missing) — tests create it up front.
        try FileManager.default.createDirectory(at: libraryFolder, withIntermediateDirectories: true)
        wav = FileManager.default.temporaryDirectory
            .appendingPathComponent("grp-\(UUID().uuidString).wav")
        try TestAudioFile.makeSineWAV(at: wav)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: catalogDirectory.deletingLastPathComponent())
        try? FileManager.default.removeItem(at: wav)
    }

    private func makeStore(soundCount: Int = 0) throws -> (SoundStore, [Sound]) {
        let store = try SoundStore(catalogDirectory: catalogDirectory, libraryFolder: libraryFolder)
        var sounds: [Sound] = []
        for i in 0..<soundCount {
            let source = FileManager.default.temporaryDirectory
                .appendingPathComponent("grp-src-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
            let fileURL = source.appendingPathComponent("sound-\(i).wav")
            try TestAudioFile.makeSineWAV(at: fileURL)
            sounds.append(try store.importSound(from: fileURL, toGroup: nil))
        }
        return (store, sounds)
    }

    func testCreateGroupMakesDirectoryAndListsAlphabetically() throws {
        let (store, _) = try makeStore()
        _ = try store.createGroup(named: "Bravo")
        _ = try store.createGroup(named: "Alpha")

        XCTAssertEqual(store.groups.map(\.name), ["Alpha", "Bravo"])
        var isDir: ObjCBool = false
        XCTAssertTrue(FileManager.default.fileExists(
            atPath: libraryFolder.appendingPathComponent("Alpha").path, isDirectory: &isDir))
        XCTAssertTrue(isDir.boolValue)
    }

    func testGroupsPersistAcrossReload() throws {
        var soundID: UUID!
        do {
            let (store, sounds) = try makeStore(soundCount: 1)
            let group = try store.createGroup(named: "Memes")
            try store.move(sounds[0], toGroup: group)
            soundID = sounds[0].id
        }

        let reloaded = try SoundStore(catalogDirectory: catalogDirectory, libraryFolder: libraryFolder)
        XCTAssertEqual(reloaded.groups.map(\.name), ["Memes"])
        let members = reloaded.sounds(in: reloaded.groups[0])
        XCTAssertEqual(members.map(\.id), [soundID])
        XCTAssertEqual(members[0].relativePath, "Memes/sound-0.wav")
    }

    func testMoveBetweenGroupsAndUngroup() throws {
        let (store, sounds) = try makeStore(soundCount: 1)
        let a = try store.createGroup(named: "A")
        let b = try store.createGroup(named: "B")

        try store.move(sounds[0], toGroup: a)
        XCTAssertEqual(store.group(of: store.sounds[0])?.name, "A")

        try store.move(store.sounds[0], toGroup: b)
        XCTAssertEqual(store.group(of: store.sounds[0])?.name, "B")

        try store.move(store.sounds[0], toGroup: nil)
        XCTAssertNil(store.group(of: store.sounds[0]))
        XCTAssertTrue(store.ungroupedSounds.contains { $0.id == sounds[0].id })
    }

    func testMoveToSameGroupIsNoOp() throws {
        let (store, sounds) = try makeStore(soundCount: 1)
        let a = try store.createGroup(named: "A")
        try store.move(sounds[0], toGroup: a)
        let pathBefore = store.sounds[0].relativePath

        try store.move(store.sounds[0], toGroup: a)

        XCTAssertEqual(store.sounds[0].relativePath, pathBefore)
    }

    func testMoveToUnknownGroupThrows() throws {
        let (store, sounds) = try makeStore(soundCount: 1)
        let phantom = SoundGroup(name: "Nonexistent")
        XCTAssertThrowsError(try store.move(sounds[0], toGroup: phantom)) { error in
            XCTAssertEqual(error as? SoundStoreError, .groupNotFound)
        }
    }

    func testRenameGroupUpdatesFolderAndAllSharingEntries() throws {
        let (store, sounds) = try makeStore(soundCount: 1)
        let group = try store.createGroup(named: "A")
        try store.move(sounds[0], toGroup: group)
        let dup = try store.duplicate(store.sounds.first { $0.id == sounds[0].id }!)

        try store.renameGroup(group, to: "B")

        XCTAssertEqual(store.groups.map(\.name), ["B"])
        XCTAssertFalse(FileManager.default.fileExists(atPath: libraryFolder.appendingPathComponent("A").path))
        let renamed = store.sounds.filter { $0.id == sounds[0].id || $0.id == dup.id }
        XCTAssertTrue(renamed.allSatisfy { $0.relativePath == "B/sound-0.wav" },
                       "rename must update every entry sharing the file's path")
    }

    func testRenameUnknownGroupThrows() throws {
        let (store, _) = try makeStore(soundCount: 0)
        XCTAssertThrowsError(try store.renameGroup(SoundGroup(name: "Ghost"), to: "New Name")) { error in
            XCTAssertEqual(error as? SoundStoreError, .groupNotFound)
        }
    }

    func testDeleteGroupMovesFilesToRootWithCollisionSuffix() throws {
        let (store, sounds) = try makeStore(soundCount: 1)
        let group = try store.createGroup(named: "A")
        try store.move(sounds[0], toGroup: group)
        // Pre-existing root file that will collide with the moved-out file's name.
        let collidingSource = FileManager.default.temporaryDirectory
            .appendingPathComponent("grp-src-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: collidingSource, withIntermediateDirectories: true)
        let collidingFile = collidingSource.appendingPathComponent("sound-0.wav")
        try TestAudioFile.makeSineWAV(at: collidingFile)
        _ = try store.importSound(from: collidingFile, toGroup: nil)

        try store.deleteGroup(group)

        XCTAssertTrue(store.groups.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: libraryFolder.appendingPathComponent("A").path))
        let moved = store.sounds.first { $0.id == sounds[0].id }!
        XCTAssertEqual(moved.relativePath, "sound-0-2.wav")
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.fileURL(for: moved).path))
        XCTAssertEqual(store.sounds.count, 2, "sounds are relocated, not deleted")
    }

    func testGroupOfDerivesFromRelativePath() throws {
        let (store, sounds) = try makeStore(soundCount: 1)
        XCTAssertNil(store.group(of: sounds[0]))
        let group = try store.createGroup(named: "A")
        try store.move(sounds[0], toGroup: group)
        XCTAssertEqual(store.group(of: store.sounds[0])?.name, "A")
    }

    // MARK: - Name validation

    func testCreateGroupRejectsInvalidNames() throws {
        let (store, _) = try makeStore()
        for invalid in ["", "   ", "a/b", "a:b", ".hidden", "  .hidden"] {
            XCTAssertThrowsError(try store.createGroup(named: invalid), "name: \(invalid)") { error in
                XCTAssertEqual(error as? SoundStoreError, .invalidGroupName)
            }
        }
        XCTAssertTrue(store.groups.isEmpty, "no folder should be created for an invalid name")
    }

    func testRenameGroupRejectsInvalidNames() throws {
        let (store, _) = try makeStore()
        let group = try store.createGroup(named: "Original")
        for invalid in ["", "   ", "a/b", "a:b", ".hidden"] {
            XCTAssertThrowsError(try store.renameGroup(group, to: invalid), "name: \(invalid)") { error in
                XCTAssertEqual(error as? SoundStoreError, .invalidGroupName)
            }
        }
        XCTAssertEqual(store.groups.map(\.name), ["Original"], "the folder must not be renamed on validation failure")
    }

    // MARK: - Move moves every entry sharing the path

    func testMoveMovesEveryEntrySharingThePath() throws {
        let (store, sounds) = try makeStore(soundCount: 1)
        let dup = try store.duplicate(sounds[0])
        let group = try store.createGroup(named: "A")

        try store.move(sounds[0], toGroup: group)

        let moved = store.sounds.filter { $0.id == sounds[0].id || $0.id == dup.id }
        XCTAssertEqual(moved.count, 2)
        XCTAssertTrue(moved.allSatisfy { $0.relativePath == "A/sound-0.wav" },
                       "move must update every entry sharing the file's path, not just the one passed in")
        XCTAssertEqual(store.sounds.filter { $0.relativePath.hasPrefix("A/") }.count, 2)
    }

    /// M1: a member whose source file is already missing (Finder deleted
    /// it, external-drive hiccup, …) must not abort the whole delete — it's
    /// skipped. The surviving member still moves to root and the now-empty
    /// group folder still goes away; the missing entry is left with a
    /// dangling relativePath for the next scan() to prune, not
    /// force-updated to a location that doesn't exist.
    func testDeleteGroupSkipsMemberWithMissingSourceFile() throws {
        let (store, _) = try makeStore()
        let sourceDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("grp-src-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: sourceDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: sourceDir) }
        for name in ["a.wav", "z.wav"] {
            let file = sourceDir.appendingPathComponent(name)
            try TestAudioFile.makeSineWAV(at: file)
            _ = try store.importSound(from: file, toGroup: "G")
        }
        let group = store.groups.first { $0.name == "G" }!
        let zEntry = store.sounds.first { $0.relativePath == "G/z.wav" }!
        try FileManager.default.removeItem(at: store.fileURL(for: zEntry))

        XCTAssertNoThrow(try store.deleteGroup(group))

        XCTAssertTrue(FileManager.default.fileExists(
            atPath: libraryFolder.appendingPathComponent("a.wav").path),
            "surviving member must still be moved to root")
        XCTAssertEqual(store.sounds.first { $0.id == zEntry.id }?.relativePath, "G/z.wav",
                        "missing-file entry is left dangling for scan() to prune, not force-updated")
        XCTAssertFalse(store.groups.contains { $0.name == "G" },
                        "group folder must be gone even with a dangling entry left behind")
    }

    /// C1: files/folders left behind by Finder (or anything else not in the
    /// catalog) must be preserved, not permanently wiped, when their parent
    /// group is deleted — the whole folder is sent to the Trash instead of
    /// `removeItem`-ed whenever non-hidden leftovers remain. Trash contents
    /// can't be asserted portably, so this only asserts the foreign file no
    /// longer sits at its original path and the folder itself left the
    /// library, while the cataloged sound survives at the root.
    func testDeleteGroupTrashesForeignLeftoversInsteadOfDeleting() throws {
        let (store, sounds) = try makeStore(soundCount: 1)
        let group = try store.createGroup(named: "A")
        try store.move(sounds[0], toGroup: group)
        let foreignFile = libraryFolder.appendingPathComponent("A/notes.txt")
        try Data("not a sound".utf8).write(to: foreignFile)

        try store.deleteGroup(group)

        XCTAssertFalse(store.groups.contains { $0.name == "A" })
        XCTAssertFalse(FileManager.default.fileExists(
            atPath: libraryFolder.appendingPathComponent("A").path),
            "the folder must leave the library (trashed), not remain in place with the foreign file inside")
        XCTAssertFalse(FileManager.default.fileExists(atPath: foreignFile.path),
                        "foreign file must not remain at its original path")
        let moved = store.sounds.first { $0.id == sounds[0].id }!
        XCTAssertEqual(moved.relativePath, "sound-0.wav")
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.fileURL(for: moved).path),
                       "cataloged sound must still be moved to root and survive")
    }

    // MARK: - Case-insensitive group folders (M2)

    func testMoveCanonicalizesToOnDiskFolderNameCaseInsensitively() throws {
        let (store, sounds) = try makeStore(soundCount: 1)
        let onDisk = try store.createGroup(named: "rock") // mkdir "rock" on disk

        try store.move(sounds[0], toGroup: SoundGroup(name: "Rock")) // different casing

        XCTAssertEqual(store.group(of: store.sounds[0])?.name, "rock",
                        "relativePath must canonicalize to the ON-DISK folder name")
        XCTAssertTrue(FileManager.default.fileExists(
            atPath: libraryFolder.appendingPathComponent("rock/sound-0.wav").path))
        XCTAssertEqual(store.sounds(in: onDisk).map(\.id), [sounds[0].id])
        XCTAssertEqual(store.sounds(in: SoundGroup(name: "rock")).map(\.id), [sounds[0].id],
                        "visible via sounds(in:) using the on-disk-cased group")
    }

    // MARK: - Stale-struct defense in depth (I3)

    /// Grouping two duplicates (entries sharing one file) by drag: the
    /// first drop moves BOTH entries' relativePath (they share a path), so
    /// the second drop's callback — built from a struct captured BEFORE the
    /// first move — arrives stale. `move` must re-resolve the current entry
    /// by id and see it's already in the target group, not attempt to move
    /// an already-moved (or now-nonexistent) source file.
    func testMoveWithStaleStructOnSecondDuplicateIsANoOp() throws {
        let (store, sounds) = try makeStore(soundCount: 1)
        let dup = try store.duplicate(sounds[0])
        let staleDup = dup // captured BEFORE the group move below
        let group = try store.createGroup(named: "G")

        try store.move(sounds[0], toGroup: group) // moves the shared file; both entries now "G/…"

        XCTAssertNoThrow(try store.move(staleDup, toGroup: group))

        let moved = store.sounds.filter { $0.id == sounds[0].id || $0.id == dup.id }
        XCTAssertEqual(moved.count, 2)
        XCTAssertTrue(moved.allSatisfy { $0.relativePath == "G/sound-0.wav" },
                       "both entries in G")
        let filesInG = try FileManager.default.contentsOfDirectory(
            atPath: libraryFolder.appendingPathComponent("G").path)
        XCTAssertEqual(filesInG.count, 1, "file present once in G, not collision-suffixed by a bogus re-move")
    }
}
