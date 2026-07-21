# Tile Preview Button + Trim Auto-Zoom — Design

Date: 2026-07-21
Status: approved

## Overview

Two independent features:

1. **Tile preview button** — a hover-revealed headphones button on each sound
   tile that plays the sound through the monitor output only (trims and gain
   applied), so the user can audition a tile without broadcasting it to the
   call. Click toggles preview on/off.
2. **Trim auto-zoom** — when the trim selection becomes small relative to the
   visible waveform, the trim editor zooms into the selection (with padding)
   at full peak resolution. A "Full track" button restores the full view.

## Feature 1 — Tile preview button

### SoundPlayer (`Soundboard/Audio/SoundPlayer.swift`)

- Add `@Published private(set) var previewingSoundID: UUID?`.
- Add `func preview(_ sound: Sound)`:
  - Resolves the file URL via the store, computes the segment with
    `TrimMath.frameRange` using the sound's own trims (mirrors `trigger`).
  - Plays on `monitorOutput` only, reusing the existing fixed `previewID`
    (so a new preview replaces any prior one).
  - Sets `previewingSoundID = sound.id`.
  - Clears `previewingSoundID` in the `onFinished` completion, plus a
    timer-based fallback (same belt-and-braces pattern as `trigger`'s
    `scheduleFinishFallback`, because the monitor's `.dataPlayedBack`
    completion has been observed not to fire on some setups).
  - On unreadable file / invalid trim range: reports via `onError` and does
    not change state.
- `stopPreview()` additionally clears `previewingSoundID` and cancels the
  preview fallback.
- The trim editor's existing `preview(url:trimStart:trimEnd:gain:)` overload
  is unchanged and never sets `previewingSoundID`.

### SoundTileView (`Soundboard/UI/SoundTileView.swift`)

- New parameters: `isPreviewing: Bool`, `onPreviewToggle: @escaping () -> Void`.
- The icon row becomes an `HStack` with symmetric invisible spacers so the
  main play/speaker icon stays visually centered; the preview button occupies
  the right slot.
- Preview button:
  - Visible when hovering, or always while `isPreviewing` is true.
  - Idle: `headphones` symbol, secondary tint. Previewing: `stop.fill`,
    accent tint.
  - Click calls `onPreviewToggle`. Being a `Button`, it consumes the click
    and does not trigger the tile's `onTapGesture` (broadcast play).

### Tile factory (`Soundboard/UI/SoundGridView.swift`, `soundTile(...)`)

- `isPreviewing: appState.player.previewingSoundID == sound.id`
- `onPreviewToggle:` if previewing this sound → `stopPreview()`, else
  `preview(sound)`.

## Feature 2 — Trim auto-zoom

### WaveformRenderer (`Soundboard/Audio/WaveformRenderer.swift`)

- Add a range overload:
  `peaks(file:bucketCount:startTime:endTime:) throws -> [Float]`
  - Converts times to a clamped frame window, seeks `framePosition` to the
    start frame, reads only through the end frame, and buckets amplitudes
    over that window.
  - Existing full-file functions delegate to it with the full range.
- Async URL convenience gains matching optional range parameters.

### TrimZoom (new, `Soundboard/Audio/TrimZoom.swift`)

Pure math, unit-tested like `TrimMath`:

- `static func zoomWindow(selectionStart:selectionEnd:visible:fullDuration:)
  -> ClosedRange<TimeInterval>?`
  - Returns `nil` when no zoom should happen: selection length ≥ 25% of the
    visible span, or invalid/empty selection.
  - Otherwise returns the selection padded by 15% of its length on each side,
    clamped to `0...fullDuration`.
  - Rule applies recursively: a selection shrunk inside an already-zoomed
    view produces a deeper window.

### WaveformView (`Soundboard/UI/WaveformView.swift`)

- New parameter `visibleRange: ClosedRange<TimeInterval>` (callers currently
  pass the full range; time↔x mapping uses the range's bounds and span).
- Handle drags clamp to the visible range's edges.
- Playhead is hidden when outside the visible range.
- New optional `onDragEnded: (() -> Void)?` invoked when a handle drag ends —
  zoom decisions happen only on release, never mid-drag.

### TrimEditorView (`Soundboard/UI/TrimEditorView.swift`)

- New state: `visibleRange: ClosedRange<TimeInterval>?` (nil = full track)
  and a cache of the full-track peaks.
- On `onDragEnded`: call `TrimZoom.zoomWindow` with the current visible span.
  If it returns a window, re-render 400 buckets for that window on a
  background task and swap `peaks` + `visibleRange` when done.
- "Full track" button (`magnifyingglass.minus` icon, overlaid on the
  waveform's top-trailing corner, visible only while zoomed): restores the
  full range and the cached full-track peaks instantly (no re-render).
- If a range re-render fails, keep the current view unchanged.

## Error handling

- Preview of unreadable file → `onError` toast, no state change.
- Zoom re-render failure → silently keep current peaks/range.

## Testing

- Unit tests for `TrimZoom.zoomWindow` (no-zoom threshold, padding, clamping
  at file edges, recursive deepening, degenerate selections).
- Unit tests for the `WaveformRenderer` range overload (window bucketing,
  clamping, full-range equivalence with existing output).
- Build + manual verification of both UI flows in the running app.
