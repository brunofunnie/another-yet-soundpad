# Soundboard for the Masses

A macOS soundboard that other apps can hear. Your voice and your sound clips
are mixed together and sent into a virtual microphone — pick "BlackHole 2ch"
as the mic in Discord, Zoom, or any game, and everyone hears both.

## Requirements

- macOS 14 or later
- [BlackHole 2ch](https://existential.audio/blackhole/) (free, open source):
  `brew install blackhole-2ch`

## Setup

1. Install BlackHole and launch Soundboard.
2. Grant microphone access when prompted.
3. In Discord/Zoom/etc., select **BlackHole 2ch** as the input device.
4. In Soundboard's Settings (⌘,), pick your real microphone.

## Usage

- **Add sounds:** drag audio files onto the window, or click Import.
  Formats: wav, mp3, m4a, aiff, flac, caf.
- **Play:** click a tile, or assign a global hotkey (right-click → Set Hotkey…)
  that works while any app is focused.
- **Trim:** right-click → Trim… — drag the handles on the waveform. Trims are
  non-destructive; the original file is untouched.
- **Monitor:** you hear sounds through your own output too; volume and mute
  are in Settings.

## Development

```sh
brew install xcodegen
xcodegen generate
xcodebuild -project Soundboard.xcodeproj -scheme Soundboard -destination 'platform=macOS' test
```

Design docs live in `docs/superpowers/specs/`.
