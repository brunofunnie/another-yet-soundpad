import Foundation

struct Sound: Codable, Identifiable, Equatable {
    let id: UUID
    var name: String
    var fileName: String
    var trimStart: TimeInterval?
    var trimEnd: TimeInterval?
    var gain: Float = 1.0
}
