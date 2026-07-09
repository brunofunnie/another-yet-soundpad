# Library-on-Disk + Onboarding Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Sounds live as real files in a configurable library folder (default `~/Music/Soundpad`); groups are subdirectories; imports MOVE files; Duplicate gives one file many trims; Trash-backed delete; v2→v3 migration; first-launch onboarding wizard.

**Architecture:** `SoundStore` splits its two concerns explicitly: catalog metadata (`library.json`, stays in Application Support) vs. media files (user-visible library folder from UserDefaults). The filesystem is the source of truth for grouping; the catalog is the source of truth for identity/trims/gains/names. A `scan()` reconciles the two. UI keeps its interaction model; `SoundGroup` becomes a folder-derived value keyed by folder name.

**Tech Stack:** existing app (Swift 5.10, SwiftUI, macOS 14, XcodeGen). No new dependencies.

**Spec:** `docs/superpowers/specs/2026-07-09-library-on-disk-design.md`

## Global Constraints

- Catalog v3: `{ "version": 3, "sounds": [{id, name, relativePath, trimStart?, trimEnd?, gain}] }`. Decode chain: v3 → v2 `{sounds, groups}` (triggers migration) → v1 bare `[Sound]` (migration, no groups) → quarantine (`library.json.corrupt-<uuid>`, unchanged).
- `relativePath` is relative to the library folder, `/`-separated, at most ONE slash (one group level). The filename part preserves the original file name; display `name` never renames files.
- Import MOVES files (never copies). Files already under the library folder are referenced in place. Name collisions → `-2`, `-3` suffixes.
- Duplicates = multiple catalog entries with the same `relativePath`. File operations (move to group, group rename/delete) update ALL entries sharing that path. Deleting the LAST entry for a path moves the file to the macOS Trash (`FileManager.trashItem`); otherwise catalog-only.
- Transaction order: file operation first, then catalog persist; on persist failure, reverse the file operation best-effort and rethrow. Publish only after successful persist (existing pattern).
- Groups derive from FIRST-LEVEL subdirectories (hidden dirs and deeper nesting ignored). Empty folders are valid (empty pads). Group order: alphabetical.
- Scan (launch + Rescan + after app-initiated file ops): disk files not in catalog → new sounds (audio extensions: wav, mp3, m4a, aiff, aif, flac, caf; fire `onImport`); catalog entries with missing files → pruned (fire `onDelete` per entry so hotkeys reset).
- UserDefaults keys: `libraryFolderPath` (String, default `~/Music/Soundpad` resolved via `FileManager.default.homeDirectoryForCurrentUser`), `onboardingShown` (Bool).
- Migration must preserve sound `id`s (hotkeys are keyed by id) and trims/gains/names; grouped sounds land in subfolders named after their group.
- Build/test: `xcodegen generate && xcodebuild -project Soundboard.xcodeproj -scheme Soundboard -destination 'platform=macOS' test` (72 green at baseline; SoundGroup-era tests will be replaced).
- Commits: Conventional Commits, subject ≤ 50 chars.

---

### Task 1: Model v3 + SoundStore core (paths, import-move, duplicate, delete, scan)

**Files:**
- Modify: `Soundboard/Library/Sound.swift`
- Modify: `Soundboard/Library/SoundStore.swift`
- Delete: `Soundboard/Library/SoundGroup.swift` content is REPLACED (see Task 2 — in this task make it a folder-derived value so the project keeps compiling):
- Modify: `SoundboardTests/SoundStoreTests.swift`, `SoundboardTests/SoundGroupTests.swift` (rewrite affected tests)
- Test: `SoundboardTests/LibraryScanTests.swift`

**Interfaces:**
- Consumes: existing transactional persist pattern, quarantine, onImport/onDelete hooks, `TestAudioFile`.
- Produces:
  - `Sound` gains `relativePath: String` (replaces `fileName`), custom `init(from:)` keeps `decodeIfPresent` gain default AND accepts legacy key `fileName` as fallback for `relativePath` (needed by the v2 decode in Task 3).
  - `struct SoundGroup: Identifiable, Equatable { let name: String; var id: String { name } }`
  - `SoundStore.init(catalogDirectory: URL, libraryFolder: URL) throws` — creates both directories; `static func defaultCatalogDirectory() -> URL` (old defaultRoot), `static func defaultLibraryFolder() -> URL` (`~/Music/Soundpad`).
  - `var libraryFolder: URL { get }` + `func setLibraryFolder(_ url: URL)` (re-points, creates if needed, rescans).
  - `func fileURL(for sound: Sound) -> URL` (libraryFolder + relativePath).
  - `@discardableResult func importSound(from sourceURL: URL, toGroup groupName: String?) throws -> Sound` — validates audio, computes destination (root or `groupName/`), MOVES (in-place reference when source already under libraryFolder — no move, relativePath computed from location), collision-suffixes, appends entry, persists; on persist failure moves the file back.
  - `@discardableResult func duplicate(_ sound: Sound) throws -> Sound` — same relativePath, copied trim/gain, name suffix " 2"/" 3"… (first free).
  - `func delete(_ sound: Sound) throws` — existence-guarded; removes entry (fires `onDelete` after successful persist, existing semantics); if no other entry shares the relativePath, `trashItem` the file (best-effort `try?` AFTER persist; file-missing tolerated).
  - `func entries(sharing relativePath: String) -> [Sound]`
  - `@discardableResult func scan() throws -> (added: Int, pruned: Int)` — per Global Constraints; added sounds fire `onImport`, pruned fire `onDelete`.
  - `var groups: [SoundGroup]` (@Published, refreshed by scan/folder ops), `var ungroupedSounds: [Sound]` (no slash), `func sounds(in group: SoundGroup) -> [Sound]` (prefix `"\(group.name)/"`).
- Group mutation APIs land in Task 2; this task keeps compile-compatibility by leaving UI temporarily calling stubs is NOT allowed — instead Task 1 and Task 2 are committed together only if the suite can't compile otherwise. Prefer: implement Task 2's store-side group ops HERE if the UI won't compile without them, and leave Task 2 as UI adaptation only. (Implementer judgement; report what was needed.)

Steps: TDD. Write `LibraryScanTests.swift` covering: import-move (file physically moved, relativePath set), import collision suffix, import in-place (file already in libraryFolder root and in a subfolder → relativePath includes folder), duplicate (name " 2", shared path, independent trim), delete-with-duplicates (file stays), delete-last (file leaves libraryFolder), scan-adds (drop file into folder manually → scan → sound appears; onImport fired), scan-prunes (remove file → scan → entry gone; onDelete fired), groups list from subdirectories (alphabetical, hidden ignored). Rewrite existing `SoundStoreTests` for the new init/API (keep corrupt-quarantine + missing-gain tests working against v3). Run RED → implement → GREEN → full suite → commit `feat: library-on-disk store core`.

---

### Task 2: Groups as directories (store ops + UI adaptation)

**Files:**
- Modify: `Soundboard/Library/SoundStore.swift`, `Soundboard/UI/SoundGridView.swift`, `Soundboard/UI/GroupPadView.swift`, `Soundboard/UI/GroupPopoverView.swift`, `Soundboard/UI/SoundTileView.swift` (context-menu group types)
- Modify: `SoundboardTests/SoundGroupTests.swift` (rewrite as directory-group tests)

**Interfaces:**
- Produces (store):
  - `func createGroup(named name: String) throws -> SoundGroup` (mkdir; unique-name responsibility on caller UI via existing `nextGroupName`-style helper adapted to check folders)
  - `func renameGroup(_ group: SoundGroup, to newName: String) throws` (folder rename + rewrite all affected relativePaths in one persist)
  - `func deleteGroup(_ group: SoundGroup) throws` (move contained files to root with collision suffixes, update entries, remove folder)
  - `func move(_ sound: Sound, toGroup group: SoundGroup?) throws` (nil = root; moves the FILE, updates all entries sharing the path)
  - `func group(of sound: Sound) -> SoundGroup?` (derived from relativePath)
- UI: pads/popovers keyed by `SoundGroup.name` (String id); drag-to-pad and tile→tile flows call the new ops; tile context menu gains **"Duplicate"** (calls `store.duplicate`, toast on failure); "Move to Group" submenu unchanged in shape. Group pad count uses `sounds(in:)`. Popover resolves group by name and shows "Group deleted" fallback as today.

Steps: TDD for store ops (rename updates duplicates' paths; deleteGroup collision; move moves all sharing entries; move to same group no-op), then UI adaptation, full suite, launch check, commit `feat: groups are library subdirectories`.

---

### Task 3: Migration v1/v2 → v3

**Files:**
- Modify: `Soundboard/Library/SoundStore.swift` (load/decode chain)
- Test: `SoundboardTests/MigrationTests.swift`

**Interfaces:**
- `load()` chain: v3 decode → adopt. Else v2 (`{sounds:[{...fileName...}], groups:[{id,name,soundIDs}]}`) decode → migrate: for each sound compute target (groupName/filename if member of a group else filename), MOVE file from the OLD media dir (`catalogDirectory/Sounds/`) into libraryFolder (collision-suffix), build v3 entries preserving id/name/trims/gain, persist v3, remove old `Sounds/` if empty. Else v1 bare array → same as v2 with no groups. Else quarantine (existing).
- Missing source files during migration: entry dropped (logged), migration continues.

Steps: TDD with hand-written v2 fixture JSON + real files in a fake old `Sounds/` dir (ids preserved, grouped file lands in subfolder, trims survive, old dir removed); v1 fixture too; corrupt still quarantines. Full suite. Commit `feat: migrate catalog to library-on-disk v3`.

---

### Task 4: AppState + Settings (folder picker, Rescan, defaults)

**Files:**
- Modify: `Soundboard/App/AppState.swift`, `Soundboard/UI/SettingsView.swift`

**Interfaces:**
- AppState: store constructed with `catalogDirectory: SoundStore.defaultCatalogDirectory()` and `libraryFolder:` from `libraryFolderPath` default (write the resolved default back on first run); keeps injectable test params. `func rescanLibrary()` → `try? store.scan()` + toast summary ("Rescan: N added, M removed"). Launch scan after init (post-hotkey registration).
- Settings new "Library" section: current folder path (truncated middle), "Choose…" via `.fileImporter` (`allowedContentTypes: [.folder]`) → `store.setLibraryFolder` + persist path + toast; "Rescan" button; "Show onboarding" button (sets binding used in Task 5).
- Missing-folder banner per spec: if library folder doesn't exist at launch → StatusBanner variant offering "Create" (mkdir + scan) — folder-missing beats BlackHole banner in precedence.

Steps: implement, full suite, launch check, commit `feat: configurable library folder and rescan`.

---

### Task 5: Onboarding wizard

**Files:**
- Create: `Soundboard/UI/OnboardingView.swift`
- Modify: `Soundboard/App/ContentView.swift`, `Soundboard/UI/SettingsView.swift` (replay button wiring)

**Interfaces:**
- `OnboardingView(isPresented: Binding<Bool>)` — ember-glass sheet (~560×480): 5 pages per spec §6 (app purpose / BlackHole setup / files-are-moved + rename-never-renames-file / groups-are-folders + Duplicate / trim-hotkeys-volume dos & don'ts), SF Symbols illustrations, page dots, Back/Next (last page "Get Started"), Skip top-right. Sets `onboardingShown = true` on any dismissal.
- ContentView: `.sheet` presented when `!onboardingShown` (via `@AppStorage`) OR when Settings' replay binding fires (AppState `@Published var showOnboarding` — Settings sets it, ContentView presents on it).

Steps: implement, full suite, launch check, commit `feat: first-launch onboarding wizard`.

---

### Task 6: Docs + release-notes touch

**Files:**
- Modify: `README.md` (library folder, groups-as-folders, Duplicate, onboarding), `docs/superpowers/2026-07-08-follow-ups.md` (append: FSEvents watching follow-up; sandbox note now also covers ~/Music access if sandbox ever returns)

Steps: write, commit `docs: document library-on-disk behavior`.

Human checklist (end): migration of the real library on first launch (sounds keep trims/hotkeys, files appear in ~/Music/Soundpad with group folders), import moves file out of Downloads, Duplicate + independent trims, delete-last goes to Trash, Finder-side add/remove + Rescan, folder change in Settings, onboarding flow + replay.
