import XCTest
@testable import Soundboard

final class SoundFilterTests: XCTestCase {
    private func sound(_ name: String) -> Sound {
        Sound(id: UUID(), name: name, relativePath: "\(name).wav")
    }

    func testMatchingQueryReturnsOnlyMatches() {
        let sounds = [sound("Air Horn"), sound("Boo"), sound("Applause")]
        let result = SoundFilter.filtered(sounds, query: "Ho")
        XCTAssertEqual(result.map(\.name), ["Air Horn"])
    }

    func testNoMatchReturnsEmpty() {
        let sounds = [sound("Air Horn"), sound("Boo")]
        XCTAssertTrue(SoundFilter.filtered(sounds, query: "zzz").isEmpty)
    }

    func testMatchIsCaseInsensitive() {
        let sounds = [sound("Air Horn")]
        XCTAssertEqual(SoundFilter.filtered(sounds, query: "air horn").map(\.name), ["Air Horn"])
        XCTAssertEqual(SoundFilter.filtered(sounds, query: "AIR").map(\.name), ["Air Horn"])
    }

    func testEmptyQueryReturnsInputUnchanged() {
        let sounds = [sound("Air Horn"), sound("Boo")]
        XCTAssertEqual(SoundFilter.filtered(sounds, query: "").map(\.id), sounds.map(\.id))
    }

    func testWhitespaceOnlyQueryReturnsInputUnchanged() {
        let sounds = [sound("Air Horn"), sound("Boo")]
        XCTAssertEqual(SoundFilter.filtered(sounds, query: "   ").map(\.id), sounds.map(\.id))
    }

    func testQueryIsTrimmedBeforeMatching() {
        let sounds = [sound("Air Horn")]
        XCTAssertEqual(SoundFilter.filtered(sounds, query: "  Horn  ").map(\.name), ["Air Horn"])
    }
}
