import Foundation

/// Pure duration display logic for Feature 2 (tile duration badge). Kept
/// outside `SoundStore` (which is `@MainActor`-isolated) so it's callable
/// from plain synchronous unit tests with no actor ceremony — mirrors
/// `TrimMath`/`SoundFilter`.
enum SoundDisplay {
    /// Duration that will actually play once trims are applied: `trimEnd`
    /// (clamped to `full`) minus `trimStart` (clamped to `0`), floored at 0
    /// for a degenerate/reversed trim range. No trims set at all returns
    /// `full` unchanged.
    static func effectiveDuration(full: TimeInterval, trimStart: TimeInterval?, trimEnd: TimeInterval?) -> TimeInterval {
        guard trimStart != nil || trimEnd != nil else { return full }
        let end = min(trimEnd ?? full, full)
        let start = max(trimStart ?? 0, 0)
        return max(0, end - start)
    }

    /// `m:ss`, switching to `h:mm:ss` once the total reaches an hour.
    /// Rounds to the nearest second.
    static func formatDuration(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded())
        let hours = total / 3_600
        let minutes = (total % 3_600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%d:%02d", minutes, secs)
    }
}
