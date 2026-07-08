import AVFoundation

enum WaveformRenderer {
    /// Abs-max amplitude per bucket across all channels. Values 0...1.
    static func peaks(file: AVAudioFile, bucketCount: Int) throws -> [Float] {
        let length = Int(file.length)
        guard length > 0, bucketCount > 0 else { return [] }
        let format = file.processingFormat
        let framesPerBucket = max(1, length / bucketCount)
        var peaks = [Float](repeating: 0, count: bucketCount)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 65_536) else { return peaks }
        file.framePosition = 0
        var frameIndex = 0
        while frameIndex < length {
            try file.read(into: buffer)
            guard buffer.frameLength > 0, let channelData = buffer.floatChannelData else { break }
            let channels = Int(format.channelCount)
            for f in 0..<Int(buffer.frameLength) {
                var maxAbs: Float = 0
                for c in 0..<channels {
                    maxAbs = max(maxAbs, abs(channelData[c][f]))
                }
                let bucket = min(bucketCount - 1, (frameIndex + f) / framesPerBucket)
                peaks[bucket] = max(peaks[bucket], maxAbs)
            }
            frameIndex += Int(buffer.frameLength)
        }
        return peaks
    }

    /// Off-main-thread convenience for the UI.
    static func peaks(forFileAt url: URL, bucketCount: Int) async throws -> [Float] {
        let file = try AVAudioFile(forReading: url)
        return try peaks(file: file, bucketCount: bucketCount)
    }
}
