# Tile Preview Button + Trim Auto-Zoom Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add a monitor-only preview button to sound tiles, and auto-zoom the trim editor's waveform when the selection gets small (with a "Full track" reset).

**Architecture:** Preview reuses `SoundPlayer`'s existing monitor-only preview path, adding published `previewingSoundID` state for the tile UI. Zoom is a pure-math decision (`TrimZoom`) driven by a new range-limited peaks overload on `WaveformRenderer`; `WaveformView` learns a `visibleRange` for time↔x mapping and `TrimEditorView` orchestrates.

**Tech Stack:** Swift / SwiftUI / AVFoundation, XCTest, xcodegen-generated Xcode project.

## Global Constraints

- Spec: `docs/superpowers/specs/2026-07-21-preview-and-trim-zoom-design.md`
- Test command: `xcodebuild -project Soundboard.xcodeproj -scheme Soundboard -destination 'platform=macOS' test`
- After creating any NEW file, run `xcodegen generate` so the project picks it up.
- Zoom threshold: selection < 25% of visible span. Padding: 15% of selection length each side, clamped to `0...fullDuration`.
- Preview button: `headphones` idle / `stop.fill` while previewing; visible on hover or while previewing.
- Commit messages: conventional commits, end body with `Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>`.

---

### Task 1: TrimZoom pure math

**Files:**
- Create: `Soundboard/Audio/TrimZoom.swift`
- Test: `SoundboardTests/TrimZoomTests.swift`

**Interfaces:**
- Consumes: nothing.
- Produces: `TrimZoom.zoomWindow(selectionStart: TimeInterval, selectionEnd: TimeInterval, visible: ClosedRange<TimeInterval>, fullDuration: TimeInterval) -> ClosedRange<TimeInterval>?` — nil means "don't zoom". Task 6 consumes this.

- [ ] **Step 1: Write the failing tests**

`SoundboardTests/TrimZoomTests.swift`:

```swift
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
```

- [ ] **Step 2: Create the implementation file (empty stub), regenerate project, verify tests fail**

`Soundboard/Audio/TrimZoom.swift`:

```swift
import Foundation

enum TrimZoom {
}
```

Run:
```sh
xcodegen generate
xcodebuild -project Soundboard.xcodeproj -scheme Soundboard -destination 'platform=macOS' test -only-testing:SoundboardTests/TrimZoomTests
```
Expected: BUILD FAILS — `type 'TrimZoom' has no member 'zoomWindow'` (compile failure is this ecosystem's "failing test" for missing API).

- [ ] **Step 3: Implement**

Replace `Soundboard/Audio/TrimZoom.swift` with:

```swift
import Foundation

/// Pure math for the trim editor's auto-zoom: decides whether the current
/// selection is small enough (vs the visible span) to zoom into, and where
/// the padded zoom window lands. UI-free so it stays unit-testable.
enum TrimZoom {
    /// Zoom only when the selection is smaller than this fraction of the
    /// currently visible span.
    static let zoomThreshold: Double = 0.25
    /// Padding added on each side of the selection, as a fraction of the
    /// selection's own length.
    static let paddingFraction: Double = 0.15

    /// Returns the padded window to zoom into, or nil when no zoom should
    /// happen (selection too large, or degenerate inputs). Applies
    /// recursively: a small selection inside an already-zoomed view yields
    /// a deeper window.
    static func zoomWindow(
        selectionStart: TimeInterval,
        selectionEnd: TimeInterval,
        visible: ClosedRange<TimeInterval>,
        fullDuration: TimeInterval
    ) -> ClosedRange<TimeInterval>? {
        guard fullDuration > 0 else { return nil }
        let selectionLength = selectionEnd - selectionStart
        guard selectionLength > 0 else { return nil }
        let visibleSpan = visible.upperBound - visible.lowerBound
        guard visibleSpan > 0, selectionLength < zoomThreshold * visibleSpan else { return nil }
        let pad = selectionLength * paddingFraction
        let lower = max(0, selectionStart - pad)
        let upper = min(fullDuration, selectionEnd + pad)
        guard upper > lower else { return nil }
        return lower...upper
    }
}
```

- [ ] **Step 4: Run tests, verify pass**

Run: `xcodebuild -project Soundboard.xcodeproj -scheme Soundboard -destination 'platform=macOS' test -only-testing:SoundboardTests/TrimZoomTests`
Expected: TEST SUCCEEDED, 6 tests pass.

- [ ] **Step 5: Commit**

```sh
git add Soundboard/Audio/TrimZoom.swift SoundboardTests/TrimZoomTests.swift Soundboard.xcodeproj
git commit -m "feat: add TrimZoom window math for trim editor auto-zoom"
```

---

### Task 2: WaveformRenderer range overload

**Files:**
- Modify: `Soundboard/Audio/WaveformRenderer.swift`
- Test: `SoundboardTests/WaveformRendererTests.swift` (append tests)

**Interfaces:**
- Consumes: `TrimMath.frameRange(trimStart:trimEnd:sampleRate:fileLength:)` (existing).
- Produces:
  - `WaveformRenderer.peaks(file: AVAudioFile, bucketCount: Int, startTime: TimeInterval?, endTime: TimeInterval?) throws -> [Float]`
  - `WaveformRenderer.peaks(forFileAt url: URL, bucketCount: Int, startTime: TimeInterval? = nil, endTime: TimeInterval? = nil) async throws -> [Float]`
  - Existing full-file signatures keep working unchanged. Task 6 consumes the async range form.

- [ ] **Step 1: Write the failing tests**

Append to `SoundboardTests/WaveformRendererTests.swift` (inside the class):

```swift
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
```

- [ ] **Step 2: Run tests, verify they fail**

Run: `xcodebuild -project Soundboard.xcodeproj -scheme Soundboard -destination 'platform=macOS' test -only-testing:SoundboardTests/WaveformRendererTests`
Expected: BUILD FAILS — no `peaks(file:bucketCount:startTime:endTime:)` overload.

- [ ] **Step 3: Implement**

Replace the body of `enum WaveformRenderer` in `Soundboard/Audio/WaveformRenderer.swift` with:

```swift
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
        let format = file.processingFormat
        var peaks = [Float](repeating: 0, count: bucketCount)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 65_536) else { return peaks }
        file.framePosition = window.start
        var frameIndex = windowStart
        let windowEnd = windowStart + windowLength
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
```

- [ ] **Step 4: Run tests, verify pass (including the pre-existing renderer tests)**

Run: `xcodebuild -project Soundboard.xcodeproj -scheme Soundboard -destination 'platform=macOS' test -only-testing:SoundboardTests/WaveformRendererTests`
Expected: TEST SUCCEEDED — all old + 5 new tests pass.

- [ ] **Step 5: Commit**

```sh
git add Soundboard/Audio/WaveformRenderer.swift SoundboardTests/WaveformRendererTests.swift
git commit -m "feat: range-limited peaks rendering in WaveformRenderer"
```

---

### Task 3: SoundPlayer tile-preview state

**Files:**
- Modify: `Soundboard/Audio/SoundPlayer.swift`
- Test: `SoundboardTests/SoundPlayerTests.swift` (append tests)

**Interfaces:**
- Consumes: existing `TrimMath.frameRange`, `SoundOutput`, `store.fileURL(for:)`.
- Produces (Task 4 consumes):
  - `@Published private(set) var previewingSoundID: UUID?`
  - `func preview(_ sound: Sound)` — monitor-only, sets `previewingSoundID`.
  - `stopPreview()` now also clears `previewingSoundID`.

- [ ] **Step 1: Write the failing tests**

Append inside `SoundPlayerTests`:

```swift
    func testTilePreviewPlaysMonitorOnlyWithTrimAndSetsState() throws {
        var trimmed = sound!
        trimmed.trimStart = 0.25
        trimmed.trimEnd = 0.75
        try store.update(trimmed)
        player.preview(trimmed)
        XCTAssertEqual(mixer.played.count, 0)
        XCTAssertEqual(monitor.played.count, 1)
        XCTAssertEqual(monitor.played[0].segment.start, 11_025)
        XCTAssertEqual(monitor.played[0].segment.count, 22_050)
        XCTAssertEqual(player.previewingSoundID, sound.id)
        XCTAssertTrue(player.playingIDs.isEmpty)
    }

    func testPreviewFinishClearsPreviewState() {
        player.preview(sound)
        monitor.finishHandlers[monitor.played[0].id]?()
        XCTAssertNil(player.previewingSoundID)
    }

    func testStopPreviewStopsMonitorAndClearsState() {
        player.preview(sound)
        let previewID = monitor.played[0].id
        player.stopPreview()
        XCTAssertEqual(monitor.stopped, [previewID])
        XCTAssertNil(player.previewingSoundID)
    }

    func testPreviewMissingFileReportsErrorWithoutState() throws {
        var errors: [String] = []
        player.onError = { errors.append($0) }
        var ghost = sound!
        ghost.relativePath = "missing-\(UUID().uuidString).wav"
        player.preview(ghost)
        XCTAssertEqual(errors.count, 1)
        XCTAssertNil(player.previewingSoundID)
        XCTAssertTrue(monitor.played.isEmpty)
    }

    func testTrimEditorPreviewClearsTilePreviewState() {
        player.preview(sound)
        XCTAssertNotNil(player.previewingSoundID)
        player.preview(url: store.fileURL(for: sound), trimStart: nil, trimEnd: nil, gain: 1)
        XCTAssertNil(player.previewingSoundID)
    }
```

- [ ] **Step 2: Run tests, verify they fail**

Run: `xcodebuild -project Soundboard.xcodeproj -scheme Soundboard -destination 'platform=macOS' test -only-testing:SoundboardTests/SoundPlayerTests`
Expected: BUILD FAILS — no `preview(_ sound: Sound)` / `previewingSoundID`.

- [ ] **Step 3: Implement**

In `Soundboard/Audio/SoundPlayer.swift`:

Add below `@Published private(set) var playingIDs`:

```swift
    /// Sound currently auditioning via the tile preview button (monitor
    /// only). Nil when nothing is previewing or the trim editor owns the
    /// preview channel.
    @Published private(set) var previewingSoundID: UUID?
```

Add below `private var finishFallbacks`:

```swift
    private var previewFallback: Task<Void, Never>?
```

Add before the existing `preview(url:trimStart:trimEnd:gain:)`:

```swift
    /// Tile preview: plays the sound (trims + gain applied) on the monitor
    /// only, so the call doesn't hear it. Replaces any prior preview.
    func preview(_ sound: Sound) {
        let url = store.fileURL(for: sound)
        guard let file = try? AVAudioFile(forReading: url) else {
            onError?("Can't preview \"\(sound.name)\" — file missing or unreadable.")
            return
        }
        guard let segment = TrimMath.frameRange(
            trimStart: sound.trimStart, trimEnd: sound.trimEnd,
            sampleRate: file.processingFormat.sampleRate, fileLength: file.length)
        else {
            onError?("Can't preview \"\(sound.name)\" — trim range is invalid.")
            return
        }
        previewingSoundID = sound.id
        let duration = Double(segment.count) / file.processingFormat.sampleRate
        schedulePreviewFallback(duration: duration)
        monitorOutput.play(fileAt: url, segment: segment, gain: sound.gain, id: previewID) { [weak self] in
            // A replaced preview's completion may fire late; only clear if
            // this sound still owns the preview channel.
            guard let self, self.previewingSoundID == sound.id else { return }
            self.clearPreviewState()
        }
    }

    /// Same belt-and-braces as `scheduleFinishFallback`: clears the tile
    /// preview state if the monitor completion never arrives.
    private func schedulePreviewFallback(duration: TimeInterval) {
        previewFallback?.cancel()
        previewFallback = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(duration + 1.0))
            guard !Task.isCancelled else { return }
            self?.clearPreviewState()
        }
    }

    private func clearPreviewState() {
        previewFallback?.cancel()
        previewFallback = nil
        previewingSoundID = nil
    }
```

In the existing `preview(url:trimStart:trimEnd:gain:)`, add as the FIRST line of the body (the trim editor takes over the preview channel):

```swift
        clearPreviewState()
```

Replace `stopPreview()` with:

```swift
    func stopPreview() {
        clearPreviewState()
        monitorOutput.stop(id: previewID)
    }
```

- [ ] **Step 4: Run tests, verify pass (all SoundPlayerTests)**

Run: `xcodebuild -project Soundboard.xcodeproj -scheme Soundboard -destination 'platform=macOS' test -only-testing:SoundboardTests/SoundPlayerTests`
Expected: TEST SUCCEEDED — old + 5 new tests pass.

- [ ] **Step 5: Commit**

```sh
git add Soundboard/Audio/SoundPlayer.swift SoundboardTests/SoundPlayerTests.swift
git commit -m "feat: tile preview state and monitor-only sound preview in SoundPlayer"
```

---

### Task 4: Tile preview button UI + wiring

**Files:**
- Modify: `Soundboard/UI/SoundTileView.swift`
- Modify: `Soundboard/UI/SoundGridView.swift` (the `soundTile(...)` factory, ~line 350)

**Interfaces:**
- Consumes: `appState.player.previewingSoundID`, `preview(_:)`, `stopPreview()` from Task 3.
- Produces: `SoundTileView` gains `isPreviewing: Bool = false`, `onPreviewToggle: @escaping () -> Void = {}` init parameters.

- [ ] **Step 1: Add parameters to SoundTileView**

In `Soundboard/UI/SoundTileView.swift`, after `let onStop: () -> Void` add:

```swift
    /// True while this tile's sound is auditioning on the monitor (tile
    /// preview button). Drives the button's icon + persistent visibility.
    let isPreviewing: Bool
    let onPreviewToggle: () -> Void
```

In the init signature, after `onStop: @escaping () -> Void,` add:

```swift
         isPreviewing: Bool = false, onPreviewToggle: @escaping () -> Void = {},
```

and in the init body, after `self.onStop = onStop`:

```swift
        self.isPreviewing = isPreviewing
        self.onPreviewToggle = onPreviewToggle
```

- [ ] **Step 2: Replace the icon with an icon row**

Replace:

```swift
                Image(systemName: isPlaying ? "speaker.wave.3.fill" : "play.circle")
                    .font(.system(size: 28))
```

with:

```swift
                // Symmetric fixed-width slots keep the play icon visually
                // centered whether or not the preview button is showing.
                HStack(spacing: 6) {
                    Color.clear.frame(width: 24, height: 24)
                    Image(systemName: isPlaying ? "speaker.wave.3.fill" : "play.circle")
                        .font(.system(size: 28))
                    previewButton
                        .frame(width: 24, height: 24)
                }
```

- [ ] **Step 3: Add the preview button view**

Add above `var body:`:

```swift
    /// Monitor-only audition toggle. A Button consumes the click, so it
    /// never falls through to the tile's play tap gesture.
    @ViewBuilder private var previewButton: some View {
        if isHovering || isPreviewing {
            Button(action: onPreviewToggle) {
                Image(systemName: isPreviewing ? "stop.fill" : "headphones")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(isPreviewing ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(.secondary))
            }
            .buttonStyle(.plain)
            .help(isPreviewing ? "Stop preview" : "Preview — only you hear it")
            .transition(.opacity)
        }
    }
```

- [ ] **Step 4: Wire the factory**

In `Soundboard/UI/SoundGridView.swift`'s `soundTile(...)`, after the `onStop:` line add:

```swift
        isPreviewing: appState.player.previewingSoundID == sound.id,
        onPreviewToggle: {
            if appState.player.previewingSoundID == sound.id {
                appState.player.stopPreview()
            } else {
                appState.player.preview(sound)
            }
        },
```

- [ ] **Step 5: Build + full test suite**

Run: `xcodebuild -project Soundboard.xcodeproj -scheme Soundboard -destination 'platform=macOS' test`
Expected: TEST SUCCEEDED (UI change is compile-verified; behavior is covered by Task 3's tests).

- [ ] **Step 6: Commit**

```sh
git add Soundboard/UI/SoundTileView.swift Soundboard/UI/SoundGridView.swift
git commit -m "feat: hover preview button on sound tiles"
```

---

### Task 5: WaveformView visible range + drag-end callback

**Files:**
- Modify: `Soundboard/UI/WaveformView.swift`

**Interfaces:**
- Consumes: nothing new.
- Produces (Task 6 consumes): `WaveformView` gains `var visibleRange: ClosedRange<TimeInterval>? = nil` (nil = full track) and `var onDragEnded: (() -> Void)? = nil`. `peaks` are interpreted as spanning `visibleRange` when set.

- [ ] **Step 1: Implement**

Replace the whole `struct WaveformView` body-relevant parts so the file reads:

```swift
import SwiftUI

/// Waveform with a highlighted trim region and two draggable edge handles.
/// trimStart/trimEnd are in seconds within 0...duration. When `visibleRange`
/// is set, the peaks and the x-axis cover only that window (zoomed view).
struct WaveformView: View {
    let peaks: [Float]
    let duration: TimeInterval
    @Binding var trimStart: TimeInterval
    @Binding var trimEnd: TimeInterval
    var playheadTime: TimeInterval? = nil
    var visibleRange: ClosedRange<TimeInterval>? = nil
    /// Fired when a handle drag ends — the trim editor uses it to decide
    /// on auto-zoom (never mid-drag, so the mapping stays stable).
    var onDragEnded: (() -> Void)? = nil

    private let handleWidth: CGFloat = 10

    private var range: ClosedRange<TimeInterval> {
        visibleRange ?? 0...max(duration, 0.001)
    }

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let lower = range.lowerBound
            let span = range.upperBound - range.lowerBound
            let startX = span > 0 ? width * CGFloat((trimStart - lower) / span) : 0
            let endX = span > 0 ? width * CGFloat((trimEnd - lower) / span) : width

            ZStack(alignment: .leading) {
                Canvas { context, size in
                    guard !peaks.isEmpty else { return }
                    let barWidth = size.width / CGFloat(peaks.count)
                    for (index, peak) in peaks.enumerated() {
                        let x = CGFloat(index) * barWidth
                        let inRegion = x >= startX && x <= endX
                        let barHeight = max(1, CGFloat(peak) * size.height)
                        let rect = CGRect(x: x, y: (size.height - barHeight) / 2,
                                          width: max(0.5, barWidth * 0.8), height: barHeight)
                        context.fill(Path(rect),
                                     with: .color(inRegion ? Theme.accent : .secondary.opacity(0.4)))
                    }
                }

                if let playheadTime, span > 0, range.contains(playheadTime) {
                    Rectangle()
                        .fill(Theme.accentDeep)
                        .frame(width: 2)
                        .frame(maxHeight: .infinity)
                        .offset(x: width * CGFloat((playheadTime - lower) / span))
                }

                handle(at: startX)
                    .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .named("waveform"))
                        .onChanged { value in
                            let t = lower + Double(value.location.x / width) * span
                            trimStart = min(max(lower, t), trimEnd - 0.01)
                        }
                        .onEnded { _ in onDragEnded?() })
                handle(at: endX)
                    .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .named("waveform"))
                        .onChanged { value in
                            let t = lower + Double(value.location.x / width) * span
                            trimEnd = max(min(range.upperBound, t), trimStart + 0.01)
                        }
                        .onEnded { _ in onDragEnded?() })
            }
            .coordinateSpace(name: "waveform")
        }
    }

    private func handle(at x: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 3)
            .fill(Theme.accent)
            .frame(width: handleWidth)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle().inset(by: -8))
            .offset(x: x - handleWidth / 2)
    }
}
```

(Behavior notes: handle clamps use the visible range's edges, so while zoomed you can't drag a trim point outside the window without first going back to full view. The nil-range default `0...max(duration, 0.001)` preserves the old `duration == 0` guard behavior.)

- [ ] **Step 2: Build + tests**

Run: `xcodebuild -project Soundboard.xcodeproj -scheme Soundboard -destination 'platform=macOS' test`
Expected: TEST SUCCEEDED (existing callers compile — new params are defaulted).

- [ ] **Step 3: Commit**

```sh
git add Soundboard/UI/WaveformView.swift
git commit -m "feat: visible-range mapping and drag-end callback in WaveformView"
```

---

### Task 6: TrimEditorView auto-zoom integration

**Files:**
- Modify: `Soundboard/UI/TrimEditorView.swift`

**Interfaces:**
- Consumes: `TrimZoom.zoomWindow` (Task 1), `WaveformRenderer.peaks(forFileAt:bucketCount:startTime:endTime:)` (Task 2), `WaveformView.visibleRange`/`onDragEnded` (Task 5).
- Produces: user-facing behavior only.

- [ ] **Step 1: Add state**

In `Soundboard/UI/TrimEditorView.swift`, after `@State private var peaks: [Float] = []` add:

```swift
    /// Full-track peaks cached at load so "Full track" restores instantly.
    @State private var fullPeaks: [Float] = []
    /// Non-nil while zoomed into a sub-window of the track.
    @State private var visibleRange: ClosedRange<TimeInterval>?
    @State private var zoomRenderTask: Task<Void, Never>?
```

- [ ] **Step 2: Pass the new WaveformView parameters + overlay the Full track button**

Replace:

```swift
                WaveformView(peaks: peaks, duration: duration,
                             trimStart: $trimStart, trimEnd: $trimEnd,
                             playheadTime: playhead)
                    .frame(height: 120)
```

with:

```swift
                WaveformView(peaks: peaks, duration: duration,
                             trimStart: $trimStart, trimEnd: $trimEnd,
                             playheadTime: playhead,
                             visibleRange: visibleRange,
                             onDragEnded: handleDragEnded)
                    .frame(height: 120)
                    .overlay(alignment: .topTrailing) {
                        if visibleRange != nil {
                            Button {
                                resetZoom()
                            } label: {
                                Label("Full track", systemImage: "magnifyingglass.minus")
                                    .font(.caption)
                            }
                            .buttonStyle(.borderless)
                            .padding(4)
                            .background(.ultraThinMaterial, in: Capsule())
                            .help("Show the whole track")
                        }
                    }
```

- [ ] **Step 3: Add the zoom handlers**

Add below `stopPlayheadAnimation()`:

```swift
    /// Auto-zoom decision, made only when a handle drag ends: if the
    /// selection is small relative to the visible span, re-render peaks for
    /// a padded window around it. Failures keep the current view.
    private func handleDragEnded() {
        let visible = visibleRange ?? 0...duration
        guard let window = TrimZoom.zoomWindow(selectionStart: trimStart, selectionEnd: trimEnd,
                                               visible: visible, fullDuration: duration),
              window != visible else { return }
        let url = appState.store.fileURL(for: sound)
        zoomRenderTask?.cancel()
        zoomRenderTask = Task {
            guard let zoomed = try? await WaveformRenderer.peaks(
                      forFileAt: url, bucketCount: 400,
                      startTime: window.lowerBound, endTime: window.upperBound),
                  !zoomed.isEmpty, !Task.isCancelled else { return }
            peaks = zoomed
            visibleRange = window
        }
    }

    private func resetZoom() {
        zoomRenderTask?.cancel()
        zoomRenderTask = nil
        peaks = fullPeaks
        visibleRange = nil
    }
```

- [ ] **Step 4: Cache full peaks at load**

In `load()`, after `peaks = (try? await WaveformRenderer.peaks(forFileAt: url, bucketCount: 400)) ?? []` add:

```swift
        fullPeaks = peaks
```

- [ ] **Step 5: Full build + test suite**

Run: `xcodebuild -project Soundboard.xcodeproj -scheme Soundboard -destination 'platform=macOS' test`
Expected: TEST SUCCEEDED.

- [ ] **Step 6: Manual verification (run the app)**

Launch the app; verify:
1. Hovering a tile shows the headphones button right of the play icon; clicking it previews (audible on monitor only), icon flips to `stop.fill`, clicking again stops; clicking the tile body still broadcast-plays.
2. Open Trim… on a sound; drag a handle so the selection is < ~25% of the view → on release the waveform zooms to the selection with padding; "Full track" appears top-right and restores the full view; shrinking the selection again inside the zoomed view zooms deeper.

- [ ] **Step 7: Commit**

```sh
git add Soundboard/UI/TrimEditorView.swift
git commit -m "feat: auto-zoom trim editor waveform to small selections"
```
