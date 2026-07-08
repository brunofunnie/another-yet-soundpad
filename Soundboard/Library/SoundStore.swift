import AVFoundation
import Foundation

enum SoundStoreError: Error {
    case soundNotFound
    case groupNotFound
}

private struct Library: Codable {
    var sounds: [Sound]
    var groups: [SoundGroup]
}

@MainActor
final class SoundStore: ObservableObject {
    @Published private(set) var sounds: [Sound] = []
    @Published private(set) var groups: [SoundGroup] = []
    var onImport: ((Sound) -> Void)?
    var onDelete: ((Sound) -> Void)?

    let rootURL: URL
    var soundsDirectory: URL { rootURL.appendingPathComponent("Sounds", isDirectory: true) }
    private var catalogURL: URL { rootURL.appendingPathComponent("library.json") }

    init(rootURL: URL) throws {
        self.rootURL = rootURL
        try FileManager.default.createDirectory(at: soundsDirectory, withIntermediateDirectories: true)
        try load()
    }

    nonisolated static func defaultRoot() -> URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("SoundboardForTheMasses", isDirectory: true)
    }

    func fileURL(for sound: Sound) -> URL {
        soundsDirectory.appendingPathComponent(sound.fileName)
    }

    @discardableResult
    func importSound(from sourceURL: URL) throws -> Sound {
        _ = try AVAudioFile(forReading: sourceURL) // validate readable audio
        let baseName = sourceURL.deletingPathExtension().lastPathComponent
        let ext = sourceURL.pathExtension
        var fileName = "\(baseName).\(ext)"
        var counter = 1
        while FileManager.default.fileExists(atPath: soundsDirectory.appendingPathComponent(fileName).path) {
            counter += 1
            fileName = "\(baseName)-\(counter).\(ext)"
        }
        let destinationURL = soundsDirectory.appendingPathComponent(fileName)
        try FileManager.default.copyItem(at: sourceURL, to: destinationURL)
        let sound = Sound(id: UUID(), name: baseName, fileName: fileName)
        do {
            try persist(sounds: sounds + [sound], groups: groups)
        } catch {
            try? FileManager.default.removeItem(at: destinationURL)
            throw error
        }
        onImport?(sound)
        return sound
    }

    func update(_ sound: Sound) throws {
        guard let index = sounds.firstIndex(where: { $0.id == sound.id }) else {
            throw SoundStoreError.soundNotFound
        }
        var newSounds = sounds
        newSounds[index] = sound
        try persist(sounds: newSounds, groups: groups)
    }

    func delete(_ sound: Sound) throws {
        guard sounds.contains(where: { $0.id == sound.id }) else { return }
        var newSounds = sounds
        newSounds.removeAll { $0.id == sound.id }
        var newGroups = groups
        for index in newGroups.indices {
            newGroups[index].soundIDs.removeAll { $0 == sound.id }
        }
        try persist(sounds: newSounds, groups: newGroups)
        try? FileManager.default.removeItem(at: fileURL(for: sound))
        onDelete?(sound)
    }

    @discardableResult
    func createGroup(name: String, soundIDs: [UUID]) throws -> SoundGroup {
        let valid = soundIDs.filter { id in sounds.contains { $0.id == id } }
        var newGroups = groups
        for index in newGroups.indices {           // at-most-one-group invariant
            newGroups[index].soundIDs.removeAll { valid.contains($0) }
        }
        let group = SoundGroup(id: UUID(), name: name, soundIDs: valid)
        newGroups.append(group)
        try persist(sounds: sounds, groups: newGroups)
        groups = newGroups
        return group
    }

    func renameGroup(_ id: UUID, to name: String) throws {
        guard let index = groups.firstIndex(where: { $0.id == id }) else {
            throw SoundStoreError.groupNotFound
        }
        var newGroups = groups
        newGroups[index].name = name
        try persist(sounds: sounds, groups: newGroups)
        groups = newGroups
    }

    func deleteGroup(_ id: UUID) throws {
        var newGroups = groups
        newGroups.removeAll { $0.id == id }
        guard newGroups.count != groups.count else { return } // idempotent
        try persist(sounds: sounds, groups: newGroups)
        groups = newGroups
    }

    func move(_ soundID: UUID, toGroup groupID: UUID?) throws {
        guard sounds.contains(where: { $0.id == soundID }) else {
            throw SoundStoreError.soundNotFound
        }
        var newGroups = groups
        for index in newGroups.indices {
            newGroups[index].soundIDs.removeAll { $0 == soundID }
        }
        if let groupID {
            guard let index = newGroups.firstIndex(where: { $0.id == groupID }) else {
                throw SoundStoreError.groupNotFound
            }
            newGroups[index].soundIDs.append(soundID)
        }
        try persist(sounds: sounds, groups: newGroups)
        groups = newGroups
    }

    func group(containing soundID: UUID) -> SoundGroup? {
        groups.first { $0.soundIDs.contains(soundID) }
    }

    var ungroupedSounds: [Sound] {
        let grouped = Set(groups.flatMap(\.soundIDs))
        return sounds.filter { !grouped.contains($0.id) }
    }

    func sounds(in group: SoundGroup) -> [Sound] {
        group.soundIDs.compactMap { id in sounds.first { $0.id == id } }
    }

    private func load() throws {
        guard FileManager.default.fileExists(atPath: catalogURL.path) else { return }
        let data = try Data(contentsOf: catalogURL)
        if let library = try? JSONDecoder().decode(Library.self, from: data) {
            sounds = library.sounds
            groups = library.groups
            return
        }
        if let legacySounds = try? JSONDecoder().decode([Sound].self, from: data) {
            // v1 catalog: bare [Sound] array. Adopt with empty groups and
            // rewrite the file as v2 so future loads take the fast path above.
            sounds = legacySounds
            groups = []
            try? persist(sounds: legacySounds, groups: [])
            return
        }
        // Corrupt/incompatible catalog: quarantine it and start fresh
        // rather than bricking launch with a fatalError upstream.
        let quarantineURL = rootURL.appendingPathComponent("library.json.corrupt-\(UUID().uuidString)")
        try? FileManager.default.moveItem(at: catalogURL, to: quarantineURL)
        sounds = []
        groups = []
    }

    private func persist(sounds newSounds: [Sound], groups newGroups: [SoundGroup]) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let library = Library(sounds: newSounds, groups: newGroups)
        try encoder.encode(library).write(to: catalogURL, options: .atomic)
        sounds = newSounds
        groups = newGroups
    }
}
