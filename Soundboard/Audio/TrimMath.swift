import AVFoundation

typealias PlaybackSegment = (start: AVAudioFramePosition, count: AVAudioFrameCount)

enum TrimMath {
    /// Converts optional trim times into a playable frame range, clamped to the file.
    /// Returns nil when the resulting range is empty.
    static func frameRange(
        trimStart: TimeInterval?,
        trimEnd: TimeInterval?,
        sampleRate: Double,
        fileLength: AVAudioFramePosition
    ) -> PlaybackSegment? {
        guard sampleRate > 0, fileLength > 0 else { return nil }
        let start = min(max(0, AVAudioFramePosition(((trimStart ?? 0) * sampleRate).rounded())), fileLength)
        let rawEnd = trimEnd.map { AVAudioFramePosition(($0 * sampleRate).rounded()) } ?? fileLength
        let end = min(max(0, rawEnd), fileLength)
        guard end > start else { return nil }
        return (start, AVAudioFrameCount(end - start))
    }
}
