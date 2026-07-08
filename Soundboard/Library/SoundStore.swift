import AVFoundation
import Foundation

@MainActor
final class SoundStore: ObservableObject {
    @Published private(set) var sounds: [Sound] = []

    let rootURL: URL
    var soundsDirectory: URL { rootURL.appendingPathComponent("Sounds", isDirectory: true) }
    private var catalogURL: URL { rootURL.appendingPathComponent("library.json") }

    init(rootURL: URL) throws {
        self.rootURL = rootURL
        try FileManager.default.createDirectory(at: soundsDirectory, withIntermediateDirectories: true)
        try load()
    }

    static func defaultRoot() -> URL {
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
        try FileManager.default.copyItem(at: sourceURL, to: soundsDirectory.appendingPathComponent(fileName))
        let sound = Sound(id: UUID(), name: baseName, fileName: fileName)
        sounds.append(sound)
        try save()
        return sound
    }

    func update(_ sound: Sound) throws {
        guard let index = sounds.firstIndex(where: { $0.id == sound.id }) else { return }
        sounds[index] = sound
        try save()
    }

    func delete(_ sound: Sound) throws {
        sounds.removeAll { $0.id == sound.id }
        try? FileManager.default.removeItem(at: fileURL(for: sound))
        try save()
    }

    private func load() throws {
        guard FileManager.default.fileExists(atPath: catalogURL.path) else { return }
        sounds = try JSONDecoder().decode([Sound].self, from: Data(contentsOf: catalogURL))
    }

    private func save() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(sounds).write(to: catalogURL, options: .atomic)
    }
}
