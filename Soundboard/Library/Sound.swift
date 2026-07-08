import Foundation

struct Sound: Codable, Identifiable, Equatable {
    let id: UUID
    var name: String
    var fileName: String
    var trimStart: TimeInterval?
    var trimEnd: TimeInterval?
    var gain: Float = 1.0
}

extension Sound {
    private enum CodingKeys: String, CodingKey {
        case id, name, fileName, trimStart, trimEnd, gain
    }

    // Custom decoding so older/hand-edited catalog entries missing `gain`
    // (added after the original schema) decode with a sane default instead
    // of failing the whole catalog. Kept in an extension so the struct body
    // still gets the synthesized memberwise init.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        fileName = try container.decode(String.self, forKey: .fileName)
        trimStart = try container.decodeIfPresent(TimeInterval.self, forKey: .trimStart)
        trimEnd = try container.decodeIfPresent(TimeInterval.self, forKey: .trimEnd)
        gain = try container.decodeIfPresent(Float.self, forKey: .gain) ?? 1.0
    }
}
