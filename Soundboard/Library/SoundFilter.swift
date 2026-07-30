import Foundation

/// Pure search-filtering logic for Feature 1 (search field). Kept outside
/// `SoundStore` (which is `@MainActor`-isolated) so it's callable from plain
/// synchronous unit tests with no actor ceremony — mirrors `TrimMath`.
enum SoundFilter {
    /// Sounds whose display `name` case-insensitively contains `query`.
    /// `query` is trimmed of surrounding whitespace first; a trimmed-empty
    /// query (including whitespace-only) returns `sounds` unchanged — this
    /// is the "not searching" sentinel `SoundGridView` uses to decide
    /// between the flat search-results grid and the normal pads layout.
    static func filtered(_ sounds: [Sound], query: String) -> [Sound] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return sounds }
        let words = trimmed
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
        guard !words.isEmpty else { return sounds }
        return sounds.filter { sound in
            words.allSatisfy { sound.name.localizedCaseInsensitiveContains($0) }
        }
    }
}
