import Foundation

struct SoundGroup: Codable, Identifiable, Equatable {
    let id: UUID
    var name: String
    var soundIDs: [UUID]
}
