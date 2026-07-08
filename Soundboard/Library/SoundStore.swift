import AVFoundation
import Foundation

enum SoundStoreError: Error {
    case soundNotFound
}

@MainActor
final class SoundStore: ObservableObject {
    @Published private(set) var sounds: [Sound] = []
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
            try save(sounds + [sound])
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
        try save(newSounds)
    }

    func delete(_ sound: Sound) throws {
        guard sounds.contains(where: { $0.id == sound.id }) else { return }
        var newSounds = sounds
        newSounds.removeAll { $0.id == sound.id }
        try save(newSounds)
        try? FileManager.default.removeItem(at: fileURL(for: sound))
        onDelete?(sound)
    }

    private func load() throws {
        guard FileManager.default.fileExists(atPath: catalogURL.path) else { return }
        let data = try Data(contentsOf: catalogURL)
        do {
            sounds = try JSONDecoder().decode([Sound].self, from: data)
        } catch {
            // Corrupt/incompatible catalog: quarantine it and start fresh
            // rather than bricking launch with a fatalError upstream.
            let quarantineURL = rootURL.appendingPathComponent("library.json.corrupt-\(UUID().uuidString)")
            try? FileManager.default.moveItem(at: catalogURL, to: quarantineURL)
            sounds = []
        }
    }

    private func save(_ newSounds: [Sound]) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(newSounds).write(to: catalogURL, options: .atomic)
        sounds = newSounds
    }
}
