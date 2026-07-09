# Follow-ups after v1 review (2026-07-08)

Triaged from per-task and final whole-branch reviews. None block merge.

## Robustness
- `SoundStore.load()`: `Data(contentsOf:)` read failure (unreadable vs undecodable catalog) still throws into AppState's `fatalError` — extend recovery to cover it, and toast the user when a corrupt catalog is quarantined (currently silent).
- `TrimMath`: guard `trimStart`/`trimEnd` with `isFinite`/bounds before the Double→Int64 conversion (NaN or huge persisted values would trap).
- `TrimEditorView.load`: guard `sampleRate > 0` (NaN duration renders garbage in the editor).
- `SoundPlayerBank.removeNode(id:)` is never called — wire into the sound-delete path (player nodes accumulate on both engines over long sessions) or remove it.
- `startWithRetry` first-attempt failure is swallowed silently — add an `os.Logger` line.
- Grid UI: `try?` on rename/delete swallows store errors — surface via `showToast`.

## Tests
- Positive-control test that `onFinished` fires on natural playback completion (suppression currently only tested negatively).
- Failure-injection test for SoundStore save-rollback paths.

## Polish
- `hotkeyCenter: HotkeyCenter!` implicitly-unwrapped optional in AppState — refactor to avoid the footgun.
- `setDevicesForTesting` could be `#if DEBUG`-gated.
- Doc comment on `SoundStore.delete(_:)` stating the idempotency contract (vs `update` which throws).
- Playing-state owner when monitor engine is down: tile shows non-playing while sound plays into BlackHole.
- Import-failure toast: include reason, not just file name (spec asked for both).
- Consider sounds-only mixer mode when mic permission is denied (soundboard could still reach the virtual mic without voice).

## Release
- Distribution builds need Developer ID signing + notarization (dev builds are ad-hoc signed; hardened runtime is disabled under ad-hoc).

## Architecture notes (2026-07-08, post-debug)
- `MixerEngine` binds both `inputNode` and `outputNode` to a single private aggregate device fusing the selected mic and BlackHole — a dual-device `AVAudioEngine` (input bound to mic, output bound to BlackHole) gets zero IO cycles on macOS, so `AVAudioPlayerNode.play()` never fires and no mic audio flows.
- App sandbox (`com.apple.security.app-sandbox`) was removed from `Soundboard.entitlements` after it interfered with reliable Core Audio IO under ad-hoc signing on this machine; revisit re-enabling it (with proper audio/file entitlements) for App-Store-style hardening at distribution time.

## Library-on-disk follow-ups (2026-07-09)
- **Live FSEvents folder watching:** Currently, Rescan is manual; consider implementing `FSEvents` for real-time monitoring of the library folder so changes made in Finder appear automatically.
- **Migration adoption probe:** The adoption probe for legacy catalogs should skip slash-containing `fileName` values (these only appear in hand-edited catalogs and indicate malformed file paths).
- **Empty Sounds/ directory:** After app kill (e.g., force quit) between persist and cleanup, an empty `Sounds/` directory may remain; this is cosmetic but could be swept up in periodic maintenance.
- **Sandbox security-scoped bookmark:** If app sandboxing is re-enabled at distribution time, the library folder path in `~/Music` will require a persistent security-scoped bookmark to maintain access across app launches.
- **Onboarding replay:** Clicking the replay button for the onboarding wizard while the main window is closed is inert (wizard appears behind a closed window); the flow only activates after app restart. Consider adding logic to bring the window to front or queue the wizard for the next launch.

## Post-final-review follow-ups (2026-07-09, library-on-disk)
- scan() knownPaths comparison is case-sensitive — Finder-side case-rename of a group folder could double-add entries (narrow residual of the fixed case-folding issue).
- deleteGroup reversal path lost its regression test when rewritten to skip-missing; needs failure injection.
- Consider confirmation when switching the library folder to one containing none of the current files (switch+back destroys trims/hotkeys via prune).
- README note: cloud-synced (dataless) placeholder files read as missing and get pruned by Rescan.
