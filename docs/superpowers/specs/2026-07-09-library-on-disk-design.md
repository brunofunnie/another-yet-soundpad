# Library-on-Disk + Onboarding — Design

**Date:** 2026-07-09
**Status:** Approved
**Baseline:** v1.0.0 on `main` (72 tests green)

## Scope

Rework sound storage from copy-into-app-container to a user-visible library folder where the filesystem is the source of truth for structure; add sound duplicates (one file, many trims); add a first-launch onboarding wizard.

## Decisions (user-confirmed)

1. **Import moves files** (not copies) into the library folder; files already inside are referenced in place.
2. **Groups are real subdirectories** of the library folder — group membership IS file location.
3. **Trash-backed delete:** deleting the last sound referencing a file moves the file to macOS Trash; deleting a group moves its files to the library root and removes the folder.
4. **Onboarding wizard** on first launch explaining features and dos/don'ts.

## 1. Library folder

- Setting "Library folder" in Settings (folder picker + path display), stored as `libraryFolderPath` in UserDefaults. Default `~/Music/Soundpad`, created on demand.
- Changing the folder re-points the app (no automatic move of contents) and triggers a rescan. A note in Settings says files are managed inside this folder.
- The catalog `library.json` remains in Application Support (app metadata, not user files). It references sounds by **relative path within the library folder**.

## 2. Files and scanning

- **Import** (drag-drop or picker): source file is **moved** into the library folder — into the root, or into a group's subfolder when dropped on a pad or inside its popover. Name collision on move → `-2`, `-3` suffixes. Unreadable audio → toast, file not moved.
- Import of a file already under the library folder → referenced where it is (no move).
- **Sound model (catalog v3):** `{id, name, relativePath, trimStart?, trimEnd?, gain}`. `relativePath` preserves the original filename on disk; `name` is the display name (rename feature unchanged — renames never touch the file).
- **Scan** (launch + Rescan button in Settings + after every app-initiated file operation): one level deep. Audio files on disk missing from the catalog → added as new sounds (name = filename sans extension). Catalog entries whose file is gone → removed, including their hotkeys. Non-audio files ignored. Directories deeper than one level ignored.

## 3. Groups = subdirectories

- `SoundGroup` model is replaced by directory facts: a group is a first-level subdirectory of the library folder; its sounds are the catalog entries whose `relativePath` is inside it. `soundIDs` disappears.
- Create group = create folder; rename group = rename folder (catalog `relativePath`s updated in the same transaction); move sound to group = move file (all duplicate entries of that file move with it); ungroup = move file to root; delete group = move contained files to root, delete folder. All exposed through the existing UI (pads, popovers, drag & drop, context menus) with unchanged interaction.
- Group ordering: alphabetical by folder name.

## 4. Duplicates

- Context menu "Duplicate" on any sound tile: creates a new catalog entry with the same `relativePath`, copied trim/gain, display name + " 2" (then " 3", …). No file operation.
- Each duplicate has independent name, trim, gain, hotkey.
- Duplicates share the file's location: they always appear in the group where the file lives; "Move to Group" on any duplicate moves the file and therefore all its entries.
- Delete: entry removed from catalog and its hotkey reset; if it was the **last** entry referencing that file, the file moves to macOS Trash (`FileManager.trashItem`).

## 5. Migration (v2 → v3)

On first run with a v2 catalog: create the library folder; move every file from Application Support `Sounds/` into it — grouped sounds into subfolders named after their group, ungrouped into the root; rewrite the catalog as v3 preserving ids (hotkeys keep working), names, trims, gains. Legacy v1/v2 decode chain retained; corrupt-quarantine behavior unchanged. Old `Sounds/` folder removed if left empty.

## 6. Onboarding

- Ember-glass sheet on first launch (flag `onboardingShown` in UserDefaults), replayable via "Show onboarding" button in Settings.
- 5 slides, Back/Next, page dots, Skip: ① what the app does (voice + sounds → virtual mic); ② setup (install BlackHole, pick it as input in Discord/Zoom); ③ importing & files (files are MOVED into your library folder; renaming a tile never renames the file); ④ groups are real folders on disk + Duplicate shares one file across many trims; ⑤ trimming, hotkeys, per-sound volume — dos & don'ts (e.g. don't move/delete library files in Finder while unaware — Rescan recovers).
- Pure SwiftUI, no new dependencies.

## 7. Error handling

- Move/mkdir/rename/trash failures → toast with reason; catalog state only changes after successful file operations (transactional order: file op first, then catalog persist; on persist failure, file op is reversed best-effort).
- Missing library folder at launch (e.g. external drive) → banner offering "Create" / "Choose another"; engines unaffected.

## 8. Testing

- Unit (temp-dir library): import-move + collision, in-place reference, scan add/prune, group folder ops incl. rename updating relative paths, duplicate create/delete semantics incl. last-entry-trashes-file (assert file left directory; trash itself may be asserted via `FileManager.trashItem` return), migration v2→v3 preserving ids/trims/groups.
- Existing suite: SoundGroup-era tests replaced by directory-based equivalents; the rest stays green.
- Manual: onboarding flow, Finder-side edits + Rescan, folder change in Settings.

## Out of scope

- Live FSEvents watching (Rescan covers it) — follow-up.
- Nested groups; multi-folder libraries; iCloud paths special-casing.
