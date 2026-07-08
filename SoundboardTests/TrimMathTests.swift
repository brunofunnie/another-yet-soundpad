import XCTest
import AVFoundation
@testable import Soundboard

final class TrimMathTests: XCTestCase {
    // 1s file at 44.1k
    let rate = 44_100.0
    let length: AVAudioFramePosition = 44_100

    func testNilTrimsPlayWholeFile() {
        let r = TrimMath.frameRange(trimStart: nil, trimEnd: nil, sampleRate: rate, fileLength: length)
        XCTAssertEqual(r?.start, 0)
        XCTAssertEqual(r?.count, 44_100)
    }

    func testStartOnly() {
        let r = TrimMath.frameRange(trimStart: 0.5, trimEnd: nil, sampleRate: rate, fileLength: length)
        XCTAssertEqual(r?.start, 22_050)
        XCTAssertEqual(r?.count, 22_050)
    }

    func testEndOnly() {
        let r = TrimMath.frameRange(trimStart: nil, trimEnd: 0.25, sampleRate: rate, fileLength: length)
        XCTAssertEqual(r?.start, 0)
        XCTAssertEqual(r?.count, 11_025)
    }

    func testEndClampedToFileLength() {
        let r = TrimMath.frameRange(trimStart: nil, trimEnd: 99, sampleRate: rate, fileLength: length)
        XCTAssertEqual(r?.count, 44_100)
    }

    func testNegativeStartClampedToZero() {
        let r = TrimMath.frameRange(trimStart: -3, trimEnd: nil, sampleRate: rate, fileLength: length)
        XCTAssertEqual(r?.start, 0)
    }

    func testDegenerateRangeReturnsNil() {
        XCTAssertNil(TrimMath.frameRange(trimStart: 0.5, trimEnd: 0.5, sampleRate: rate, fileLength: length))
        XCTAssertNil(TrimMath.frameRange(trimStart: 0.9, trimEnd: 0.1, sampleRate: rate, fileLength: length))
    }

    func testEmptyFileReturnsNil() {
        XCTAssertNil(TrimMath.frameRange(trimStart: nil, trimEnd: nil, sampleRate: rate, fileLength: 0))
    }

    func testStartBeyondFileReturnsNil() {
        XCTAssertNil(TrimMath.frameRange(trimStart: 2.0, trimEnd: nil, sampleRate: rate, fileLength: length))
    }
}
