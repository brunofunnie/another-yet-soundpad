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

    func testBucketsPartitionEvenlyWhenLengthNotDivisible() throws {
        // First half silent, second half loud, frame count not divisible by bucket count.
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("wf-split-\(UUID().uuidString).wav")
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
        let frameCount: AVAudioFrameCount = 999
        // Scope the writer so the WAV header is finalized before reading;
        // otherwise the reader sees length 0.
        do {
            let file = try AVAudioFile(forWriting: url, settings: format.settings)
            let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount)!
            buffer.frameLength = frameCount
            for i in 0..<Int(frameCount) {
                buffer.floatChannelData![0][i] = i < 500 ? 0.0 : 0.8
            }
            try file.write(from: buffer)
        }

        let peaks = try WaveformRenderer.peaks(file: try AVAudioFile(forReading: url), bucketCount: 100)
        XCTAssertEqual(peaks.count, 100)
        // With proportional mapping the silent/loud boundary lands at ~bucket 50.
        XCTAssertEqual(peaks[25], 0.0, accuracy: 0.001)
        XCTAssertEqual(peaks[75], 0.8, accuracy: 0.05)
        // The old floor-division bug piled everything into the last bucket; ensure
        // buckets just past the boundary are loud too (not only the final one).
        XCTAssertEqual(peaks[55], 0.8, accuracy: 0.05)
        // Discriminating check: under the old floor mapping (framesPerBucket = 9)
        // bucket 52 spans silent frames 468...476 and reads 0.0; proportional
        // mapping puts loud frames 520...529 there, so it must read 0.8.
        XCTAssertEqual(peaks[52], 0.8, accuracy: 0.05)
    }

    /// 1s file: first half silent, second half 0.8 loud.
    func makeHalfLoudWAV() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("wf-half-\(UUID().uuidString).wav")
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
        let frameCount: AVAudioFrameCount = 44_100
        do {
            let file = try AVAudioFile(forWriting: url, settings: format.settings)
            let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount)!
            buffer.frameLength = frameCount
            for i in 0..<Int(frameCount) {
                buffer.floatChannelData![0][i] = i < 22_050 ? 0.0 : 0.8
            }
            try file.write(from: buffer)
        }
        return url
    }

    func testRangePeaksLoudWindow() throws {
        let file = try AVAudioFile(forReading: try makeHalfLoudWAV())
        let peaks = try WaveformRenderer.peaks(file: file, bucketCount: 50,
                                               startTime: 0.5, endTime: 1.0)
        XCTAssertEqual(peaks.count, 50)
        for peak in peaks { XCTAssertEqual(peak, 0.8, accuracy: 0.001) }
    }

    func testRangePeaksSilentWindow() throws {
        let file = try AVAudioFile(forReading: try makeHalfLoudWAV())
        let peaks = try WaveformRenderer.peaks(file: file, bucketCount: 50,
                                               startTime: 0.0, endTime: 0.5)
        XCTAssertEqual(peaks.max() ?? 1, 0.0)
    }

    func testRangeStraddlingBoundary() throws {
        let file = try AVAudioFile(forReading: try makeHalfLoudWAV())
        // 0.25...0.75: first half of the window silent, second half loud.
        let peaks = try WaveformRenderer.peaks(file: file, bucketCount: 100,
                                               startTime: 0.25, endTime: 0.75)
        XCTAssertEqual(peaks[10], 0.0, accuracy: 0.001)
        XCTAssertEqual(peaks[90], 0.8, accuracy: 0.001)
    }

    func testDegenerateRangeReturnsEmpty() throws {
        let file = try AVAudioFile(forReading: try makeHalfLoudWAV())
        XCTAssertEqual(try WaveformRenderer.peaks(file: file, bucketCount: 50,
                                                  startTime: 0.7, endTime: 0.7), [])
        XCTAssertEqual(try WaveformRenderer.peaks(file: file, bucketCount: 50,
                                                  startTime: 0.9, endTime: 0.1), [])
    }

    func testNilRangeMatchesFullFilePeaks() throws {
        let url = try makeWAV(amplitude: 0.6)
        let full = try WaveformRenderer.peaks(file: try AVAudioFile(forReading: url), bucketCount: 40)
        let ranged = try WaveformRenderer.peaks(file: try AVAudioFile(forReading: url), bucketCount: 40,
                                                startTime: nil, endTime: nil)
        XCTAssertEqual(full, ranged)
    }
}
