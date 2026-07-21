import AVFoundation

enum WaveformRenderer {
    /// Abs-max amplitude per bucket across all channels. Values 0...1.
    static func peaks(file: AVAudioFile, bucketCount: Int) throws -> [Float] {
        try peaks(file: file, bucketCount: bucketCount, startTime: nil, endTime: nil)
    }

    /// Range-limited variant: buckets only `startTime..<endTime` (nil = file
    /// edge). Times are clamped to the file; an empty window returns [].
    static func peaks(file: AVAudioFile, bucketCount: Int,
                      startTime: TimeInterval?, endTime: TimeInterval?) throws -> [Float] {
        guard bucketCount > 0 else { return [] }
        guard let window = TrimMath.frameRange(
            trimStart: startTime, trimEnd: endTime,
            sampleRate: file.processingFormat.sampleRate, fileLength: file.length)
        else { return [] }
        let windowStart = Int(window.start)
        let windowLength = Int(window.count)
        let windowEnd = windowStart + windowLength
        let format = file.processingFormat
        var peaks = [Float](repeating: 0, count: bucketCount)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 65_536) else { return peaks }
        file.framePosition = window.start
        var frameIndex = windowStart
        while frameIndex < windowEnd {
            try file.read(into: buffer)
            guard buffer.frameLength > 0, let channelData = buffer.floatChannelData else { break }
            let channels = Int(format.channelCount)
            let usable = min(Int(buffer.frameLength), windowEnd - frameIndex)
            for f in 0..<usable {
                var maxAbs: Float = 0
                for c in 0..<channels {
                    maxAbs = max(maxAbs, abs(channelData[c][f]))
                }
                let bucket = min(bucketCount - 1, (frameIndex + f - windowStart) * bucketCount / windowLength)
                peaks[bucket] = max(peaks[bucket], maxAbs)
            }
            frameIndex += Int(buffer.frameLength)
        }
        return peaks
    }

    /// Convenience overload; call from a background task for large files.
    static func peaks(forFileAt url: URL, bucketCount: Int,
                      startTime: TimeInterval? = nil, endTime: TimeInterval? = nil) async throws -> [Float] {
        let file = try AVAudioFile(forReading: url)
        return try peaks(file: file, bucketCount: bucketCount, startTime: startTime, endTime: endTime)
    }
}
