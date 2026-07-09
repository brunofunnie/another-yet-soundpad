import XCTest
@testable import Soundboard

final class SoundDisplayTests: XCTestCase {
    // MARK: - formatDuration

    func testFormatDurationUnderAMinute() {
        XCTAssertEqual(SoundDisplay.formatDuration(7), "0:07")
    }

    func testFormatDurationOverAMinute() {
        XCTAssertEqual(SoundDisplay.formatDuration(83), "1:23")
    }

    func testFormatDurationZero() {
        XCTAssertEqual(SoundDisplay.formatDuration(0), "0:00")
    }

    func testFormatDurationOverAnHour() {
        XCTAssertEqual(SoundDisplay.formatDuration(3661), "1:01:01")
    }

    func testFormatDurationRoundsToNearestSecond() {
        XCTAssertEqual(SoundDisplay.formatDuration(59.6), "1:00")
    }

    // MARK: - effectiveDuration

    func testEffectiveDurationWithNoTrimsIsFullDuration() {
        XCTAssertEqual(SoundDisplay.effectiveDuration(full: 10, trimStart: nil, trimEnd: nil), 10)
    }

    func testEffectiveDurationWithTrimStartOnly() {
        XCTAssertEqual(SoundDisplay.effectiveDuration(full: 10, trimStart: 3, trimEnd: nil), 7)
    }

    func testEffectiveDurationWithTrimEndOnly() {
        XCTAssertEqual(SoundDisplay.effectiveDuration(full: 10, trimStart: nil, trimEnd: 4), 4)
    }

    func testEffectiveDurationWithBothTrims() {
        XCTAssertEqual(SoundDisplay.effectiveDuration(full: 10, trimStart: 2, trimEnd: 8), 6)
    }

    func testEffectiveDurationClampsTrimEndBeyondFull() {
        XCTAssertEqual(SoundDisplay.effectiveDuration(full: 10, trimStart: nil, trimEnd: 99), 10)
    }

    func testEffectiveDurationClampsNegativeTrimStart() {
        XCTAssertEqual(SoundDisplay.effectiveDuration(full: 10, trimStart: -5, trimEnd: nil), 10)
    }

    func testEffectiveDurationClampsToZeroWhenDegenerate() {
        XCTAssertEqual(SoundDisplay.effectiveDuration(full: 10, trimStart: 8, trimEnd: 2), 0)
    }
}
