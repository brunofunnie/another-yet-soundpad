import XCTest
import AVFoundation
@testable import Soundboard

final class WaveformRendererTests: XCTestCase {
    func makeWAV(amplitude: Float) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("wf-\(UUID().uuidString).wav")
        try TestAudioFile.makeSineWAV(at: url, duration: 0.5, amplitude: amplitude)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    func testBucketCountRespected() throws {
        let file = try AVAudioFile(forReading: try makeWAV(amplitude: 0.5))
        let peaks = try WaveformRenderer.peaks(file: file, bucketCount: 100)
        XCTAssertEqual(peaks.count, 100)
    }

    func testSinePeaksNearAmplitude() throws {
        let file = try AVAudioFile(forReading: try makeWAV(amplitude: 0.8))
        let peaks = try WaveformRenderer.peaks(file: file, bucketCount: 50)
        // Every bucket spans many sine cycles, so every peak should be ~0.8.
        for peak in peaks {
            XCTAssertEqual(peak, 0.8, accuracy: 0.05)
        }
    }

    func testSilenceIsZero() throws {
        let file = try AVAudioFile(forReading: try makeWAV(amplitude: 0.0))
        let peaks = try WaveformRenderer.peaks(file: file, bucketCount: 50)
        XCTAssertEqual(peaks.max() ?? 1, 0.0)
    }

    func testZeroBucketsReturnsEmpty() throws {
        let file = try AVAudioFile(forReading: try makeWAV(amplitude: 0.5))
        XCTAssertEqual(try WaveformRenderer.peaks(file: file, bucketCount: 0), [])
    }
}
