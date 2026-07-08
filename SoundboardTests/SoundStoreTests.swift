import XCTest
@testable import Soundboard

@MainActor
final class SoundStoreTests: XCTestCase {
    var root: URL!
    var sourceWAV: URL!

    override func setUp() async throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("SoundStoreTests-\(UUID().uuidString)", isDirectory: true)
        sourceWAV = FileManager.default.temporaryDirectory
            .appendingPathComponent("src-\(UUID().uuidString).wav")
        try TestAudioFile.makeSineWAV(at: sourceWAV)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: root)
        try? FileManager.default.removeItem(at: sourceWAV)
    }

    func testImportCopiesFileAndAppendsSound() throws {
        let store = try SoundStore(rootURL: root)
        let sound = try store.importSound(from: sourceWAV)
        XCTAssertEqual(store.sounds.count, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.fileURL(for: sound).path))
        XCTAssertEqual(sound.gain, 1.0)
        XCTAssertNil(sound.trimStart)
    }

    func testImportDuplicateNameGetsUniqueFileName() throws {
        let store = try SoundStore(rootURL: root)
        let a = try store.importSound(from: sourceWAV)
        let b = try store.importSound(from: sourceWAV)
        XCTAssertNotEqual(a.fileName, b.fileName)
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.fileURL(for: b).path))
    }

    func testImportRejectsNonAudioFile() throws {
        let junk = FileManager.default.temporaryDirectory
            .appendingPathComponent("junk-\(UUID().uuidString).wav")
        try Data("not audio".utf8).write(to: junk)
        defer { try? FileManager.default.removeItem(at: junk) }
        let store = try SoundStore(rootURL: root)
        XCTAssertThrowsError(try store.importSound(from: junk))
        XCTAssertEqual(store.sounds.count, 0)
    }

    func testPersistenceRoundTrip() throws {
        var imported: Sound!
        do {
            let store = try SoundStore(rootURL: root)
            imported = try store.importSound(from: sourceWAV)
            var edited = imported!
            edited.trimStart = 0.25
            edited.trimEnd = 0.75
            edited.name = "Air horn"
            try store.update(edited)
        }
        let reloaded = try SoundStore(rootURL: root)
        XCTAssertEqual(reloaded.sounds.count, 1)
        XCTAssertEqual(reloaded.sounds[0].name, "Air horn")
        XCTAssertEqual(reloaded.sounds[0].trimStart, 0.25)
        XCTAssertEqual(reloaded.sounds[0].id, imported.id)
    }

    func testUpdateUnknownSoundThrowsSoundNotFound() throws {
        let store = try SoundStore(rootURL: root)
        let ghost = Sound(id: UUID(), name: "Ghost", fileName: "ghost.wav")
        XCTAssertThrowsError(try store.update(ghost)) { error in
            XCTAssertEqual(error as? SoundStoreError, .soundNotFound)
        }
        XCTAssertEqual(store.sounds.count, 0)
    }

    func testDeleteRemovesSoundAndFile() throws {
        let store = try SoundStore(rootURL: root)
        let sound = try store.importSound(from: sourceWAV)
        let url = store.fileURL(for: sound)
        try store.delete(sound)
        XCTAssertTrue(store.sounds.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    func testDeleteFiresOnDeleteOnceAfterSuccess() throws {
        let store = try SoundStore(rootURL: root)
        let sound = try store.importSound(from: sourceWAV)
        var deleted: [Sound] = []
        store.onDelete = { deleted.append($0) }
        try store.delete(sound)
        XCTAssertEqual(deleted.map(\.id), [sound.id])
    }

    func testDeleteUnknownSoundDoesNotFireOnDelete() throws {
        let store = try SoundStore(rootURL: root)
        var fired = false
        store.onDelete = { _ in fired = true }
        let ghost = Sound(id: UUID(), name: "ghost", fileName: "ghost.wav")
        try store.delete(ghost)
        XCTAssertFalse(fired)
    }

    func testCorruptCatalogRecoversEmptyAndRenamesFileAside() throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Data("{definitely not json".utf8).write(to: root.appendingPathComponent("library.json"))
        let store = try SoundStore(rootURL: root)
        XCTAssertTrue(store.sounds.isEmpty)
        let names = try FileManager.default.contentsOfDirectory(atPath: root.path)
        XCTAssertTrue(names.contains { $0.hasPrefix("library.json.corrupt-") })
        XCTAssertFalse(names.contains("library.json"))
    }

    func testDecodeMissingGainDefaultsToOne() throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let json = #"[{"id":"00000000-0000-0000-0000-000000000001","name":"x","fileName":"x.wav"}]"#
        try Data(json.utf8).write(to: root.appendingPathComponent("library.json"))
        let store = try SoundStore(rootURL: root)
        XCTAssertEqual(store.sounds.count, 1)
        XCTAssertEqual(store.sounds[0].gain, 1.0)
        XCTAssertNil(store.sounds[0].trimStart)
    }
}
