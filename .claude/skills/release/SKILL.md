---
name: release
description: Use when shipping a new version of Another Yet Soundpad to GitHub — cutting a release, deploying a DMG, tagging a version, or when the user says "release", "deploy", "new version", or "cut vX.Y.Z".
---

# Releasing Another Yet Soundpad

Ships the current `main` as a versioned DMG on GitHub Releases. Everything is scripted except choosing the version number and writing the notes.

## Version number

Ask the user only if ambiguous; otherwise: new features since last tag → bump MINOR (1.1.0 → 1.2.0); fixes only → bump PATCH. Check what changed: `git log $(git describe --tags --abbrev=0)..HEAD --oneline`.

## Steps (in this order — each gates the next)

1. **Preconditions:** no MODIFIED/staged files, on `main`, synced (`git status`, `git pull --rebase`). Untracked tool dirs (`.serena/`, scratch files) are normal here and don't block. `gh auth status` logged in.
2. **Bump version in `project.yml`:** under `targets.Soundboard.settings.base` set `MARKETING_VERSION: "X.Y.Z"` and increment `CURRENT_PROJECT_VERSION` by 1 (integer; if the keys are absent, add them with `CURRENT_PROJECT_VERSION: 1`). This feeds CFBundleShortVersionString via GENERATE_INFOPLIST_FILE — never edit Xcode UI or pbxproj (gitignored, regenerated).
3. **Test:** `xcodegen generate && xcodebuild -project Soundboard.xcodeproj -scheme Soundboard -destination 'platform=macOS' test` → must end `** TEST SUCCEEDED **`. Failing tests = stop, no release.
4. **Commit the bump:** `git add project.yml && git commit -m "chore: bump version to X.Y.Z"` then `git push`.
5. **Package:** `./scripts/make-dmg.sh X.Y.Z` (lowercase `scripts/`; it runs the Release build itself — do NOT run `build-app.sh` separately first). Output: `build/Another-Yet-Soundpad-X.Y.Z.dmg`.
6. **Smoke:** `open "build/Another Yet Soundpad.app"`, wait ~5s, `pgrep -f "Another Yet Soundpad"` alive, then quit via `osascript -e 'tell application "Another Yet Soundpad" to quit'`. Also verify the bump landed: `defaults read "$(pwd)/build/Another Yet Soundpad.app/Contents/Info" CFBundleShortVersionString` → X.Y.Z.
7. **Tag:** `git tag vX.Y.Z && git push origin vX.Y.Z`.
8. **Release notes:** write to a temp file. User-facing prose (features/fixes grouped, not raw git log), derived from `git log <prev-tag>..HEAD --oneline`. ALWAYS append the standing install block:

   ```markdown
   ## Requirements
   - macOS 14+, Apple Silicon
   - [BlackHole 2ch](https://existential.audio/blackhole/) — `brew install blackhole-2ch`

   ## Install
   1. Open the DMG, drag **Another Yet Soundpad** to Applications.
   2. First launch: app is not notarized — right-click → **Open** → Open
      (or `xattr -cr "/Applications/Another Yet Soundpad.app"`).
   ```
9. **Publish:** `gh release create vX.Y.Z "build/Another-Yet-Soundpad-X.Y.Z.dmg" --title "Another Yet Soundpad X.Y.Z" --notes-file <tempfile>`.
10. **Verify:** command prints the release URL; `gh release view vX.Y.Z --json assets -q '.assets[].name'` lists the DMG. Report the URL.

## Common mistakes

- Skipping step 3: a release with red tests shipped broken audio once in review history — tests gate the tag.
- `Scripts/` (capital S) — the folder is `scripts/`.
- Editing version anywhere but `project.yml` — pbxproj is regenerated and gitignored.
- Raw `git log` as release notes — write for users; commit subjects are for developers.
- Forgetting the install block — the app is ad-hoc signed until notarization lands; without the right-click-Open note users think the DMG is broken.
