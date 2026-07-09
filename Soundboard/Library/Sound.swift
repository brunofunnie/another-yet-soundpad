import Foundation

struct Sound: Codable, Identifiable, Equatable {
    let id: UUID
    var name: String
    /// Path of the backing file relative to the library folder, `/`-separated,
    /// at most one slash (root file, or `GroupName/file.ext`). The filename
    /// component preserves the original on-disk name; `name` is the display
    /// name only — renaming a sound never touches the file.
    var relativePath: String
    var trimStart: TimeInterval?
    var trimEnd: TimeInterval?
    var gain: Float = 1.0
}

extension Sound {
    private enum CodingKeys: String, CodingKey {
        case id, name, relativePath, fileName, trimStart, trimEnd, gain
    }

    // Custom decoding so older/hand-edited catalog entries missing `gain`
    // (added after the original schema) decode with a sane default instead
    // of failing the whole catalog, AND so v2/v1 catalog entries (which used
    // the key `fileName` instead of `relativePath`) still decode — needed by
    // the v2/v1 migration in Task 3. Kept in an extension so the struct body
    // still gets the synthesized memberwise init.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        if let path = try container.decodeIfPresent(String.self, forKey: .relativePath) {
            relativePath = path
        } else {
            relativePath = try container.decode(String.self, forKey: .fileName)
        }
        trimStart = try container.decodeIfPresent(TimeInterval.self, forKey: .trimStart)
        trimEnd = try container.decodeIfPresent(TimeInterval.self, forKey: .trimEnd)
        gain = try container.decodeIfPresent(Float.self, forKey: .gain) ?? 1.0
    }

    // Explicit encode (paired with the explicit decode above) so the catalog
    // is always written back out in v3 shape, keyed by `relativePath` —
    // never `fileName`, even if this instance was decoded from a legacy key.
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(relativePath, forKey: .relativePath)
        try container.encodeIfPresent(trimStart, forKey: .trimStart)
        try container.encodeIfPresent(trimEnd, forKey: .trimEnd)
        try container.encode(gain, forKey: .gain)
    }
}
