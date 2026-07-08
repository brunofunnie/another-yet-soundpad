import AVFoundation

enum TestAudioFile {
    /// Writes a mono sine-wave WAV for tests.
    static func makeSineWAV(
        at url: URL,
        duration: Double = 1.0,
        sampleRate: Double = 44_100,
        frequency: Double = 440,
        amplitude: Float = 0.5,
        channels: AVAudioChannelCount = 1
    ) throws {
        let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: channels)!
        let file = try AVAudioFile(forWriting: url, settings: format.settings)
        let frameCount = AVAudioFrameCount(duration * sampleRate)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount)!
        buffer.frameLength = frameCount
        for i in 0..<Int(frameCount) {
            let sample = Float(sin(2 * .pi * frequency * Double(i) / sampleRate))
            for c in 0..<Int(channels) {
                buffer.floatChannelData![c][i] = sample * amplitude
            }
        }
        try file.write(from: buffer)
    }
}
