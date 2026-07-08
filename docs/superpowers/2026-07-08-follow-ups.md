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
