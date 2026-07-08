# Soundboard for the Masses — Design

**Date:** 2026-07-08
**Status:** Approved

## Purpose

A native macOS soundboard app. The user triggers sound clips that other applications (Discord, Zoom, games) hear through a virtual microphone, mixed live with the user's real voice. Sounds are imported by drag-and-drop or file picker and trimmed with a visual waveform editor.

## Decisions (user-confirmed)

1. **Virtual mic:** Rely on the free BlackHole 2ch driver. The app detects it and shows a guided install banner when missing (pkg link + `brew install blackhole-2ch`). We do not bundle it (GPL-3.0) and do not write our own driver for v1.
2. **Routing:** Real mic + soundboard sounds are mixed by the app and sent into BlackHole. Target apps select "BlackHole 2ch" as their input and hear voice and sounds together. The app must be running to act as the mixer.
3. **Monitoring:** Triggered sounds also play on the user's own output device, with a separate monitor volume slider and mute toggle.
4. **Triggering:** Clickable grid tiles plus assignable per-sound global hotkeys that work while any app is focused.
5. **Trim model:** Non-destructive. Original file is kept; trim start/end are metadata applied at playback time. Re-editable, no quality loss.
6. **Engine architecture:** Dual `AVAudioEngine`.

## Architecture

```
Mic ──▶ [Engine A mixer] ──▶ BlackHole ──▶ Discord/Zoom
              ▲
Sound file ──┤ (scheduleSegment: trim range applied)
             │
Sound file ──▶ [Engine B mixer] ──▶ Headphones (monitor volume)
```

- **Engine A (MixerEngine):** input node bound to the selected physical mic, main mixer, output bound to BlackHole. Sound player nodes attach to the mixer. Mic passthrough runs continuously while the app is active.
- **Engine B (MonitorEngine):** sound player nodes only, output bound to the selected monitor device (default system output by default).
- A trigger schedules the same trimmed segment on both engines simultaneously.

## Stack

- Swift, SwiftUI, macOS 14 minimum.
- AVFoundation: `AVAudioEngine`, `AVAudioPlayerNode`, `AVAudioFile`.
- CoreAudio C API only for: device enumeration, binding engines to specific devices (`kAudioOutputUnitProperty_CurrentDevice`), hot-plug notifications (`AudioObjectAddPropertyListener`).
- [KeyboardShortcuts](https://github.com/sindresorhus/KeyboardShortcuts) (SPM) for global hotkeys — Carbon `RegisterEventHotKey` based, works in the sandbox, no Input Monitoring permission.
- XcodeGen with a committed `project.yml` for reproducible project generation.
- Distribution: direct download, Developer ID signed + notarized. Not App Store.

## Components

| Unit | Responsibility | Depends on |
|---|---|---|
| `AudioDeviceManager` | Enumerate input/output devices, detect BlackHole presence, publish device hot-plug changes | CoreAudio |
| `MixerEngine` | Engine A: mic → mixer → BlackHole; hosts sound player nodes | AVFoundation, AudioDeviceManager |
| `MonitorEngine` | Engine B: sound player nodes → monitor device; monitor volume/mute | AVFoundation, AudioDeviceManager |
| `SoundPlayer` | `trigger(sound)` / `stop(sound)` facade; schedules trim segment on both engines; retriggering a sound restarts it, distinct sounds overlap | MixerEngine, MonitorEngine |
| `SoundStore` | `Sound` model + JSON persistence; import copies files into the library | Foundation |
| `WaveformRenderer` | Async decode → peak downsampling for waveform display | AVFoundation |
| `SoundGridView` | Tile grid; click plays; context menu: trim, rename, set hotkey, delete; drag-and-drop import; toolbar file-picker import | SoundStore, SoundPlayer |
| `TrimEditorView` | Waveform canvas, draggable start/end handles, preview playback of the selected range | WaveformRenderer, SoundPlayer |
| `SettingsView` | Mic picker, monitor device picker, mic/monitor volume, BlackHole status + install guide | AudioDeviceManager |

## Data model

```swift
struct Sound: Codable, Identifiable {
    let id: UUID
    var name: String
    var fileName: String      // relative to library Sounds/ folder
    var trimStart: TimeInterval?
    var trimEnd: TimeInterval?
    var gain: Float           // per-sound gain, default 1.0
    // hotkey stored by KeyboardShortcuts under a per-sound key name
}
```

- Library root: `~/Library/Application Support/SoundboardForTheMasses/`
- Sound files copied into `Sounds/` on import (originals can be deleted by the user).
- Catalog persisted as `library.json`.
- Accepted formats: anything `AVAudioFile` opens (wav, mp3, m4a, aiff, flac, caf).

## Data flow

1. **Import:** drop or pick file → validate with `AVAudioFile` → copy into `Sounds/` → append to catalog → decode peaks async → tile appears.
2. **Trigger:** click or hotkey → `SoundPlayer` computes frame range from trim metadata → `AVAudioPlayerNode.scheduleSegment` on Engine A and Engine B.
3. **Trim:** editor writes `trimStart`/`trimEnd` back to the catalog; playback picks it up immediately.
4. **Device change:** settings selection or hot-plug event → affected engine stops, rebinds device, restarts.

## Error handling

- **BlackHole missing:** persistent banner with install instructions; app remains usable for monitor-only playback.
- **Mic permission denied:** explainer view with a deep link to System Settings → Privacy → Microphone.
- **Device disconnected mid-session:** engine falls back to the system default device; non-blocking toast informs the user.
- **Unsupported/corrupt file on import:** toast with the file name and reason; import of other dropped files continues.
- **Engine start failure:** one automatic rebuild-and-retry; on repeat failure, surface the error with a retry button.

## Testing

- **Unit:** SoundStore persistence round-trip, trim frame-range math (including nil/degenerate ranges), peak downsampling correctness.
- **Integration:** offline render of the engine graph to verify a scheduled segment produces the expected sample count.
- **Manual checklist:** QuickTime recording with BlackHole as input hears voice + triggered sound; Discord/Zoom smoke test; hotkey fires while another app is focused; unplugging a USB mic falls back cleanly.

## Out of scope (v1)

- Custom virtual audio driver (possible v2, replaces BlackHole dependency).
- Sound packs, cloud sync, effects (pitch/reverb), MIDI triggering.
- Multiple simultaneous soundboards/profiles.
