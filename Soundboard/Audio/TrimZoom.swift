import Foundation

/// Pure math for the trim editor's auto-zoom: decides whether the current
/// selection is small enough (vs the visible span) to zoom into, and where
/// the padded zoom window lands. UI-free so it stays unit-testable.
enum TrimZoom {
    /// Zoom only when the selection is smaller than this fraction of the
    /// currently visible span.
    static let zoomThreshold: Double = 0.25
    /// Padding added on each side of the selection, as a fraction of the
    /// selection's own length.
    static let paddingFraction: Double = 0.15

    /// Returns the padded window to zoom into, or nil when no zoom should
    /// happen (selection too large, or degenerate inputs). Applies
    /// recursively: a small selection inside an already-zoomed view yields
    /// a deeper window.
    static func zoomWindow(
        selectionStart: TimeInterval,
        selectionEnd: TimeInterval,
        visible: ClosedRange<TimeInterval>,
        fullDuration: TimeInterval
    ) -> ClosedRange<TimeInterval>? {
        guard fullDuration > 0 else { return nil }
        let selectionLength = selectionEnd - selectionStart
        guard selectionLength > 0 else { return nil }
        let visibleSpan = visible.upperBound - visible.lowerBound
        guard visibleSpan > 0, selectionLength < zoomThreshold * visibleSpan else { return nil }
        let pad = selectionLength * paddingFraction
        let lower = max(0, selectionStart - pad)
        let upper = min(fullDuration, selectionEnd + pad)
        guard upper > lower else { return nil }
        return lower...upper
    }
}
