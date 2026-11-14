# Another Yet Soundpad

A macOS soundboard that other apps can hear. Your voice and your sound clips
are mixed together and sent into a virtual microphone — pick "BlackHole 2ch"
as the mic in Discord, Zoom, or any game, and everyone hears both.

## Electron / Linux version

A separate [Electron version for Linux](https://github.com/brunofunnie/another-yet-soundpad-electron)
is available. This repository remains the native macOS app written in Swift;
the Electron project has its own repository and independent history.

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

### Sound Library

Sounds are stored in a configurable library folder (default: `~/Music/Soundpad`).
You can change this in Settings. When you import audio files, they are **moved**
(not copied) into the library folder. You can organize them into groups by
creating subdirectories in the Finder — these appear as collapsible groups in
the app. Use **Rescan** (in Settings) to pick up any changes made directly in
the Finder.

### Playing & Editing

- **Add sounds:** drag audio files onto the window, or click Import.
  Formats: wav, mp3, m4a, aiff, flac, caf.
- **Play:** click a tile, or assign a global hotkey (right-click → Set Hotkey…)
  that works while any app is focused.
- **Duplicate:** right-click → Duplicate creates a new tile for the same sound file.
  Each tile has independent trim settings, volume, and hotkey.
- **Trim:** right-click → Trim… — drag the handles on the waveform. Trims are
  non-destructive; the original file is untouched.
- **Delete:** right-click → Delete removes the tile. If it's the last tile for a
  file, the file is moved to Trash.
- **Monitor:** you hear sounds through your own output too; volume and mute
  are in Settings.

### First Launch

On first launch, an onboarding wizard will guide you through selecting your
library folder and microphone. You can replay this wizard anytime via Settings.

## Development

```sh
brew install xcodegen
xcodegen generate
xcodebuild -project Soundboard.xcodeproj -scheme Soundboard -destination 'platform=macOS' test
```

Design docs live in `docs/superpowers/specs/`.
