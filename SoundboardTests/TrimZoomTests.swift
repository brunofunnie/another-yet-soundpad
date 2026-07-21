import XCTest
@testable import Soundboard

final class TrimZoomTests: XCTestCase {
    func testLargeSelectionDoesNotZoom() {
        // 30% of the visible span — above the 25% threshold.
        XCTAssertNil(TrimZoom.zoomWindow(selectionStart: 0, selectionEnd: 3,
                                         visible: 0...10, fullDuration: 10))
    }

    func testSmallSelectionZoomsWithPadding() {
        // 1s selection in a 10s view → zoom. Padding = 0.15s each side.
        let w = TrimZoom.zoomWindow(selectionStart: 4, selectionEnd: 5,
                                    visible: 0...10, fullDuration: 10)
        XCTAssertEqual(w?.lowerBound ?? -1, 3.85, accuracy: 0.001)
        XCTAssertEqual(w?.upperBound ?? -1, 5.15, accuracy: 0.001)
    }

    func testWindowClampedToFileEdges() {
        let w = TrimZoom.zoomWindow(selectionStart: 0, selectionEnd: 1,
                                    visible: 0...10, fullDuration: 10)
        XCTAssertEqual(w?.lowerBound, 0)
        let w2 = TrimZoom.zoomWindow(selectionStart: 9, selectionEnd: 10,
                                     visible: 0...10, fullDuration: 10)
        XCTAssertEqual(w2?.upperBound, 10)
    }

    func testRecursiveDeepening() {
        // Already zoomed to 4...6; a 0.2s selection is <25% of that 2s span.
        let w = TrimZoom.zoomWindow(selectionStart: 4.8, selectionEnd: 5.0,
                                    visible: 4...6, fullDuration: 10)
        XCTAssertEqual(w?.lowerBound ?? -1, 4.77, accuracy: 0.001)
        XCTAssertEqual(w?.upperBound ?? -1, 5.03, accuracy: 0.001)
    }

    func testSelectionAtThresholdInsideZoomedViewDoesNotZoom() {
        // 0.5s selection is exactly 25% of the 2s visible span — no zoom.
        XCTAssertNil(TrimZoom.zoomWindow(selectionStart: 4.5, selectionEnd: 5.0,
                                         visible: 4...6, fullDuration: 10))
    }

    func testDegenerateInputsReturnNil() {
        XCTAssertNil(TrimZoom.zoomWindow(selectionStart: 5, selectionEnd: 5,
                                         visible: 0...10, fullDuration: 10))
        XCTAssertNil(TrimZoom.zoomWindow(selectionStart: 6, selectionEnd: 5,
                                         visible: 0...10, fullDuration: 10))
        XCTAssertNil(TrimZoom.zoomWindow(selectionStart: 0, selectionEnd: 1,
                                         visible: 0...10, fullDuration: 0))
        XCTAssertNil(TrimZoom.zoomWindow(selectionStart: 0, selectionEnd: 0.1,
                                         visible: 5...5, fullDuration: 10))
    }
}
