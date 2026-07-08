import XCTest
import AVFoundation
@testable import Soundboard

@MainActor
final class SoundPlayerBankTests: XCTestCase {
    var engine: AVAudioEngine!
    var mixer: AVAudioMixerNode!
    var bank: SoundPlayerBank!
    var wavURL: URL!

    override func setUp() async throws {
        engine = AVAudioEngine()
        mixer = engine.mainMixerNode
        let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2)!
        try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 4096)
        try engine.start()
        bank = SoundPlayerBank(engine: engine, mixer: mixer)
        wavURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("bank-\(UUID().uuidString).wav")
        try TestAudioFile.makeSineWAV(at: wavURL, duration: 0.5, amplitude: 0.8)
    }

    override func tearDown() async throws {
        engine.stop()
        try? FileManager.default.removeItem(at: wavURL)
    }

    /// Renders n frames and returns the max absolute sample value seen.
    func renderMaxAmplitude(frames: AVAudioFrameCount) throws -> Float {
        let buffer = AVAudioPCMBuffer(
            pcmFormat: engine.manualRenderingFormat,
            frameCapacity: engine.manualRenderingMaximumFrameCount)!
        var maxAbs: Float = 0
        var rendered: AVAudioFrameCount = 0
        while rendered < frames {
            let toRender = min(buffer.frameCapacity, frames - rendered)
            let status = try engine.renderOffline(toRender, to: buffer)
            guard status == .success else { break }
            for c in 0..<Int(buffer.format.channelCount) {
                for f in 0..<Int(buffer.frameLength) {
                    maxAbs = max(maxAbs, abs(buffer.floatChannelData![c][f]))
                }
            }
            rendered += buffer.frameLength
        }
        return maxAbs
    }

    func testPlayProducesAudibleOutput() throws {
        bank.play(fileAt: wavURL, segment: (start: 0, count: 22_050), gain: 1.0, id: UUID(), onFinished: {})
        let amplitude = try renderMaxAmplitude(frames: 8192)
        XCTAssertGreaterThan(amplitude, 0.1)
    }

    func testGainZeroIsSilent() throws {
        bank.play(fileAt: wavURL, segment: (start: 0, count: 22_050), gain: 0.0, id: UUID(), onFinished: {})
        let amplitude = try renderMaxAmplitude(frames: 8192)
        XCTAssertEqual(amplitude, 0.0, accuracy: 0.001)
    }

    func testStopSilencesOutput() throws {
        let id = UUID()
        bank.play(fileAt: wavURL, segment: (start: 0, count: 22_050), gain: 1.0, id: id, onFinished: {})
        _ = try renderMaxAmplitude(frames: 4096) // let it start
        bank.stop(id: id)
        let after = try renderMaxAmplitude(frames: 8192)
        XCTAssertEqual(after, 0.0, accuracy: 0.001)
    }

    func testMissingFileDoesNotCrash() {
        let missing = URL(fileURLWithPath: "/nonexistent/nope.wav")
        bank.play(fileAt: missing, segment: (start: 0, count: 100), gain: 1.0, id: UUID(), onFinished: {})
        // No assertion needed — absence of a crash is the pass condition.
    }

    func testStopSuppressesPendingCompletion() throws {
        let id = UUID()
        let stale = expectation(description: "stale completion must not fire")
        stale.isInverted = true
        bank.play(fileAt: wavURL, segment: (start: 0, count: 22_050), gain: 1.0, id: id) { stale.fulfill() }
        _ = try renderMaxAmplitude(frames: 4096) // let it start
        bank.stop(id: id) // bumps generation, node.stop() fires interrupted completion
        wait(for: [stale], timeout: 1.0)
    }

    func testRetriggerSuppressesPreviousCompletion() throws {
        let id = UUID()
        let stale = expectation(description: "first trigger's completion must not fire")
        stale.isInverted = true
        bank.play(fileAt: wavURL, segment: (start: 0, count: 22_050), gain: 1.0, id: id) { stale.fulfill() }
        _ = try renderMaxAmplitude(frames: 4096)
        bank.play(fileAt: wavURL, segment: (start: 0, count: 22_050), gain: 1.0, id: id) { } // retrigger: internal node.stop() fires old completion
        wait(for: [stale], timeout: 1.0)
    }

    func testFormatChangeOnSameIdReconnectsWithoutCrash() throws {
        let stereoURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("bank-stereo-\(UUID().uuidString).wav")
        try TestAudioFile.makeSineWAV(at: stereoURL, duration: 0.5, amplitude: 0.8, channels: 2)
        addTeardownBlock { try? FileManager.default.removeItem(at: stereoURL) }
        let id = UUID()
        bank.play(fileAt: wavURL, segment: (start: 0, count: 4_410), gain: 1.0, id: id, onFinished: {})
        _ = try renderMaxAmplitude(frames: 2_048)
        bank.play(fileAt: stereoURL, segment: (start: 0, count: 4_410), gain: 1.0, id: id, onFinished: {})
        // The reconnect (disconnect + connect with a new format) triggers an
        // internal engine reconfiguration pause, so give it more render
        // frames than a fresh connect needs before audio flows again.
        let amplitude = try renderMaxAmplitude(frames: 16_384)
        XCTAssertGreaterThan(amplitude, 0.1)
    }
}
