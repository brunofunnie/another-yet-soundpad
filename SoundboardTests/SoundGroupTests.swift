import XCTest
@testable import Soundboard

@MainActor
final class SoundGroupTests: XCTestCase {
    var root: URL!
    var wav: URL!

    override func setUp() async throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("SoundGroupTests-\(UUID().uuidString)", isDirectory: true)
        wav = FileManager.default.temporaryDirectory
            .appendingPathComponent("grp-\(UUID().uuidString).wav")
        try TestAudioFile.makeSineWAV(at: wav)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: root)
        try? FileManager.default.removeItem(at: wav)
    }

    func makeStore(soundCount: Int = 0) throws -> (SoundStore, [Sound]) {
        let store = try SoundStore(rootURL: root)
        var sounds: [Sound] = []
        for _ in 0..<soundCount { sounds.append(try store.importSound(from: wav)) }
        return (store, sounds)
    }

    func testLegacyCatalogMigratesToV2() throws {
        // v1 catalog: bare [Sound] array
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let legacy = #"[{"id":"00000000-0000-0000-0000-000000000001","name":"old","fileName":"old.wav"}]"#
        try Data(legacy.utf8).write(to: root.appendingPathComponent("library.json"))
        let store = try SoundStore(rootURL: root)
        XCTAssertEqual(store.sounds.count, 1)
        XCTAssertTrue(store.groups.isEmpty)
        // File rewritten as v2 (object with sounds/groups keys)
        let data = try Data(contentsOf: root.appendingPathComponent("library.json"))
        let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        XCTAssertNotNil(object?["sounds"])
        XCTAssertNotNil(object?["groups"])
    }

    func testGroupsPersistAcrossReload() throws {
        var groupID: UUID!
        do {
            let (store, sounds) = try makeStore(soundCount: 2)
            groupID = try store.createGroup(name: "Memes", soundIDs: [sounds[0].id]).id
        }
        let reloaded = try SoundStore(rootURL: root)
        XCTAssertEqual(reloaded.groups.count, 1)
        XCTAssertEqual(reloaded.groups[0].id, groupID)
        XCTAssertEqual(reloaded.groups[0].name, "Memes")
        XCTAssertEqual(reloaded.groups[0].soundIDs.count, 1)
    }

    func testAtMostOneGroupInvariant() throws {
        let (store, sounds) = try makeStore(soundCount: 1)
        let a = try store.createGroup(name: "A", soundIDs: [sounds[0].id])
        let b = try store.createGroup(name: "B", soundIDs: [sounds[0].id])
        XCTAssertFalse(store.groups.first { $0.id == a.id }!.soundIDs.contains(sounds[0].id))
        XCTAssertTrue(store.groups.first { $0.id == b.id }!.soundIDs.contains(sounds[0].id))
    }

    func testMoveBetweenGroupsAndUngroup() throws {
        let (store, sounds) = try makeStore(soundCount: 1)
        let a = try store.createGroup(name: "A", soundIDs: [])
        let b = try store.createGroup(name: "B", soundIDs: [])
        try store.move(sounds[0].id, toGroup: a.id)
        XCTAssertEqual(store.group(containing: sounds[0].id)?.id, a.id)
        try store.move(sounds[0].id, toGroup: b.id)
        XCTAssertEqual(store.group(containing: sounds[0].id)?.id, b.id)
        try store.move(sounds[0].id, toGroup: nil)
        XCTAssertNil(store.group(containing: sounds[0].id))
    }

    func testMoveToUnknownGroupThrows() throws {
        let (store, sounds) = try makeStore(soundCount: 1)
        XCTAssertThrowsError(try store.move(sounds[0].id, toGroup: UUID())) { error in
            XCTAssertEqual(error as? SoundStoreError, .groupNotFound)
        }
    }

    func testDeleteGroupReturnsSoundsToGrid() throws {
        let (store, sounds) = try makeStore(soundCount: 1)
        let group = try store.createGroup(name: "A", soundIDs: [sounds[0].id])
        XCTAssertFalse(store.ungroupedSounds.contains { $0.id == sounds[0].id })
        try store.deleteGroup(group.id)
        XCTAssertTrue(store.groups.isEmpty)
        XCTAssertTrue(store.ungroupedSounds.contains { $0.id == sounds[0].id })
        XCTAssertEqual(store.sounds.count, 1) // sound NOT deleted
    }

    func testDeleteSoundRemovesItFromGroup() throws {
        let (store, sounds) = try makeStore(soundCount: 1)
        let group = try store.createGroup(name: "A", soundIDs: [sounds[0].id])
        try store.delete(sounds[0])
        XCTAssertTrue(store.groups.first { $0.id == group.id }!.soundIDs.isEmpty)
    }

    func testSoundsInGroupPreservesOrderAndSkipsMissing() throws {
        let (store, sounds) = try makeStore(soundCount: 3)
        let group = try store.createGroup(
            name: "A", soundIDs: [sounds[2].id, sounds[0].id, UUID()])
        let members = store.sounds(in: store.groups.first { $0.id == group.id }!)
        XCTAssertEqual(members.map(\.id), [sounds[2].id, sounds[0].id])
    }

    /// `createGroup` filters phantom IDs at write time, so it can never
    /// produce a group with a dangling member — the only way to exercise
    /// `sounds(in:)`'s skip-missing path is to hand-write a v2 catalog with
    /// a dangling ID already baked in and reload.
    func testDanglingGroupMemberSkippedAndNotCounted() throws {
        let (_, sounds) = try makeStore(soundCount: 1)
        let realID = sounds[0].id
        let danglingID = UUID()

        let catalogURL = root.appendingPathComponent("library.json")
        let data = try Data(contentsOf: catalogURL)
        var object = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        object["groups"] = [[
            "id": UUID().uuidString,
            "name": "Mixed",
            "soundIDs": [realID.uuidString, danglingID.uuidString],
        ]]
        try JSONSerialization.data(withJSONObject: object).write(to: catalogURL)

        let reloaded = try SoundStore(rootURL: root)
        XCTAssertEqual(reloaded.groups.count, 1)
        let members = reloaded.sounds(in: reloaded.groups[0])
        XCTAssertEqual(members.map(\.id), [realID])
    }

    func testRenameUnknownGroupThrows() throws {
        let (store, _) = try makeStore(soundCount: 0)
        XCTAssertThrowsError(try store.renameGroup(UUID(), to: "New Name")) { error in
            XCTAssertEqual(error as? SoundStoreError, .groupNotFound)
        }
    }
}
