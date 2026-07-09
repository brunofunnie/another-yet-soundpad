import AVFoundation
import Foundation

enum SoundStoreError: Error {
    case soundNotFound
    case groupNotFound
    case invalidGroupName
    /// The configured library folder doesn't exist (deleted, unmounted
    /// external drive, …). Thrown by `scan()` instead of pruning — a missing
    /// folder must never wipe the catalog.
    case libraryFolderMissing
    /// A mutator tried to persist while `legacyMigrationPending` is set
    /// (see that property's doc comment) — writing now would clobber the
    /// still-in-place legacy catalog file that the next launch needs to
    /// retry migration against.
    case migrationPending
}

/// Audio file extensions recognized by `scan()` (Global Constraints).
private let audioExtensions: Set<String> = ["wav", "mp3", "m4a", "aiff", "aif", "flac", "caf"]

/// Catalog v3 on-disk shape: `{ "version": 3, "sounds": [...] }`. Groups are
/// NOT part of the catalog — they're derived from the library folder's
/// first-level subdirectories (see `refreshGroups()`).
private struct LibraryV3: Codable {
    var version: Int
    var sounds: [Sound]
}

/// v2 catalog shape (pre-library-on-disk): `{sounds: [...], groups: [...]}`.
/// `sounds` decodes via `Sound`'s existing `fileName`-fallback `init(from:)`
/// (Sound.swift), so each entry's `relativePath` lands as the bare legacy
/// filename — exactly the name under the old `catalogDirectory/Sounds/`
/// media dir. Detected structurally by `isLegacyCatalog` and consumed only
/// by `migrateLegacyCatalog`.
private struct LibraryV2: Codable {
    var sounds: [Sound]
    var groups: [LegacyGroup]
}

private struct LegacyGroup: Codable {
    var id: UUID
    var name: String
    var soundIDs: [UUID]
}

@MainActor
final class SoundStore: ObservableObject {
    @Published private(set) var sounds: [Sound] = []
    @Published private(set) var groups: [SoundGroup] = []
    /// Full-file duration (header read only, not the trimmed/effective
    /// duration) keyed by `relativePath`. Populated asynchronously by
    /// `refreshDurations()` — see its doc comment. UI computes each sound's
    /// EFFECTIVE (trimmed) duration from this plus that sound's own
    /// trimStart/trimEnd (`SoundDisplay.effectiveDuration`).
    @Published private(set) var durations: [String: TimeInterval] = [:]
    /// Ids of entries dropped by the last legacy-catalog migration (no
    /// source file and nothing adoptable at the destination). Empty when no
    /// migration ran. KeyboardShortcuts persists key combos per-id in
    /// UserDefaults, so AppState uses this to clear bindings that would
    /// otherwise be orphaned forever.
    private(set) var migrationDroppedSoundIDs: [UUID] = []
    var onImport: ((Sound) -> Void)?
    var onDelete: ((Sound) -> Void)?

    /// Set true when `load()`'s legacy-migration attempt fails mid-persist
    /// (crash/IO error after some files were already moved). This run
    /// adopts an empty in-memory catalog for degraded-but-safe operation,
    /// and the legacy catalog file is deliberately left untouched on disk
    /// so the NEXT launch can retry migration — so while this flag is set,
    /// `persist(...)` refuses to write (would clobber that legacy file).
    /// Internal rather than `private`, as a deliberate test seam: a real
    /// mid-migration crash isn't reproducible portably in a unit test, so
    /// tests set this directly to exercise the persist guard.
    var legacyMigrationPending = false

    /// Where `library.json` (catalog metadata) lives — Application Support,
    /// not user-visible.
    let catalogDirectory: URL
    /// Where sound FILES live — user-visible, user-configurable. Groups are
    /// real first-level subdirectories of this folder.
    private(set) var libraryFolder: URL
    private var catalogURL: URL { catalogDirectory.appendingPathComponent("library.json") }

    /// Deliberately does NOT create `libraryFolder`: a configured folder
    /// that has vanished (deleted, external drive unmounted) must stay
    /// detectably missing so the UI can offer Create/Choose instead of
    /// silently resurrecting an empty folder. It's only created on explicit
    /// app-initiated writes: `setLibraryFolder(_:)`, legacy-catalog
    /// migration, and AppState's first-run default resolution.
    /// `catalogDirectory` IS created (throwing on failure — genuinely fatal);
    /// `load()`/`refreshGroups()` tolerate a missing library folder (empty
    /// groups).
    init(catalogDirectory: URL, libraryFolder: URL) throws {
        self.catalogDirectory = catalogDirectory
        self.libraryFolder = libraryFolder
        try FileManager.default.createDirectory(at: catalogDirectory, withIntermediateDirectories: true)
        try load()
        refreshGroups()
        refreshDurations()
    }

    nonisolated static func defaultCatalogDirectory() -> URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("SoundboardForTheMasses", isDirectory: true)
    }

    nonisolated static func defaultLibraryFolder() -> URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Music", isDirectory: true)
            .appendingPathComponent("Soundpad", isDirectory: true)
    }

    /// Re-points the library folder (e.g. Settings folder picker), creating
    /// it if needed, then rescans so `sounds`/`groups` reflect the new
    /// location. Best-effort: mkdir/scan failures are swallowed (mirrors the
    /// existing Rescan-button error handling upstream).
    func setLibraryFolder(_ url: URL) {
        libraryFolder = url
        // The folder itself changed, so cached durations (keyed only by
        // relativePath) can no longer be trusted even for paths that happen
        // to still resolve — they'd point at whatever file now sits at that
        // path in the NEW folder. Drop the whole cache so scan()'s
        // refreshDurations() call re-reads everything fresh.
        durations = [:]
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        try? scan()
        refreshGroups()
    }

    func fileURL(for sound: Sound) -> URL {
        libraryFolder.appendingPathComponent(sound.relativePath)
    }

    // MARK: - Durations

    /// Fire-and-forget entry point: kicks off `refreshDurationsAndWait()` on
    /// a detached `Task` so callers (`init`, `importSound`, `scan`, `move`,
    /// `renameGroup`, `deleteGroup`) never block on file header reads.
    func refreshDurations() {
        Task { await refreshDurationsAndWait() }
    }

    /// Diffs the catalog's current `relativePath`s against `durations`'
    /// cached keys: reads full-file duration headers for anything missing
    /// and drops any cached key no longer present (stale after a
    /// move/rename/delete — the old key's gone, the new one lands in
    /// "missing" and gets read fresh). File reads happen off the main actor
    /// via `Task.detached`; only the merge back into the published
    /// `durations` dictionary happens here on the main actor. Awaitable so
    /// tests can assert deterministically instead of polling — this is the
    /// test seam `refreshDurations()` wraps for production call sites.
    ///
    /// Reentrancy: two of these calls can overlap across the detached-read
    /// await (every mutator fires one), so nothing captured BEFORE that
    /// await may be written back wholesale — a pre-await snapshot of
    /// `durations` would clobber whatever an interleaved call merged in
    /// while this one's read was in flight. Only the KEY SET to read is
    /// snapshotted up front; the merge and the stale-prune both work from
    /// the CURRENT `durations`/`sounds` after the await, in one synchronous
    /// (suspension-free) block.
    @discardableResult
    func refreshDurationsAndWait() async -> [String: TimeInterval] {
        let missing = Set(sounds.map(\.relativePath)).subtracting(durations.keys)

        var patch: [String: TimeInterval] = [:]
        if !missing.isEmpty {
            let folder = libraryFolder
            patch = await Task.detached(priority: .utility) { () -> [String: TimeInterval] in
                var results: [String: TimeInterval] = [:]
                for relativePath in missing {
                    let url = folder.appendingPathComponent(relativePath)
                    guard let file = try? AVAudioFile(forReading: url), file.processingFormat.sampleRate > 0 else { continue }
                    results[relativePath] = Double(file.length) / file.processingFormat.sampleRate
                }
                return results
            }.value
        }

        // Post-await, suspension-free: merge the patch into the CURRENT
        // dictionary, then prune stale keys against the CURRENT catalog —
        // both may have changed while the read was in flight, and the prune
        // also covers a patch entry whose sound was deleted mid-read. Built
        // in a local and assigned once so observers see a single change.
        var updated = durations
        for (key, value) in patch { updated[key] = value }
        let currentPaths = Set(sounds.map(\.relativePath))
        updated = updated.filter { currentPaths.contains($0.key) }
        durations = updated
        return durations
    }

    // MARK: - Import

    /// Validates the source is readable audio, then MOVES it into the
    /// library folder (root, or `groupName/` when provided) — unless the
    /// source is already somewhere under the library folder, in which case
    /// it's referenced in place (no move; `relativePath` computed from its
    /// current location). Name collisions on move get `-2`, `-3`, … suffixes.
    /// Transaction order: file op first, then persist; on persist failure the
    /// file op is reversed best-effort and the error rethrown.
    @discardableResult
    func importSound(from sourceURL: URL, toGroup groupName: String? = nil) throws -> Sound {
        _ = try AVAudioFile(forReading: sourceURL) // validate readable audio

        // In-place reference only holds within the ≤1-slash relativePath
        // invariant (root or one group level). A file nested deeper falls
        // through to the ordinary MOVE import below, relocating it to the
        // destination (root or `groupName/`) so relativePath never gains a
        // second slash.
        if isAlreadyInLibrary(sourceURL) {
            let relativePath = relativePath(of: sourceURL)
            if relativePath.filter({ $0 == "/" }).count <= 1 {
                let name = URL(fileURLWithPath: relativePath).deletingPathExtension().lastPathComponent
                let sound = Sound(id: UUID(), name: name, relativePath: relativePath)
                try persist(sounds: sounds + [sound])
                refreshGroups()
                refreshDurations()
                onImport?(sound)
                return sound
            }
        }

        let baseName = sourceURL.deletingPathExtension().lastPathComponent
        let ext = sourceURL.pathExtension
        let destinationDirectory: URL
        if let groupName {
            destinationDirectory = libraryFolder.appendingPathComponent(groupName, isDirectory: true)
            try FileManager.default.createDirectory(at: destinationDirectory, withIntermediateDirectories: true)
        } else {
            destinationDirectory = libraryFolder
        }
        let fileName = availableFileName(base: baseName, ext: ext, in: destinationDirectory)
        let relativePath = groupName.map { "\($0)/\(fileName)" } ?? fileName
        let destinationURL = destinationDirectory.appendingPathComponent(fileName)

        try FileManager.default.moveItem(at: sourceURL, to: destinationURL)
        let sound = Sound(id: UUID(), name: baseName, relativePath: relativePath)
        do {
            try persist(sounds: sounds + [sound])
        } catch {
            try? FileManager.default.moveItem(at: destinationURL, to: sourceURL)
            throw error
        }
        refreshGroups()
        refreshDurations()
        onImport?(sound)
        return sound
    }

    /// Creates a new catalog entry pointing at the SAME file as `sound`
    /// (no file operation) with independently-editable trim/gain/name/hotkey.
    /// Display name gets the first free " 2", " 3", … suffix.
    @discardableResult
    func duplicate(_ sound: Sound) throws -> Sound {
        guard sounds.contains(where: { $0.id == sound.id }) else {
            throw SoundStoreError.soundNotFound
        }
        // Scoped to entries sharing this file's path — a same-named sound
        // backed by a DIFFERENT file must not steal the free-name slot.
        let existingNames = Set(entries(sharing: sound.relativePath).map(\.name))
        var counter = 2
        var candidateName = "\(sound.name) \(counter)"
        while existingNames.contains(candidateName) {
            counter += 1
            candidateName = "\(sound.name) \(counter)"
        }
        let newSound = Sound(id: UUID(), name: candidateName, relativePath: sound.relativePath,
                              trimStart: sound.trimStart, trimEnd: sound.trimEnd, gain: sound.gain)
        try persist(sounds: sounds + [newSound])
        onImport?(newSound)
        return newSound
    }

    /// Overwrites the entry's editable fields (name/trim/gain/…) with
    /// `sound`'s. `relativePath` is deliberately NOT taken from `sound` —
    /// it's re-resolved from the CURRENT catalog entry instead, so a stale
    /// struct captured by the UI before a concurrent move/rename can't
    /// silently revert the file's tracked location. File-location changes
    /// only ever happen through `move`/`renameGroup`/`deleteGroup`.
    func update(_ sound: Sound) throws {
        guard let index = sounds.firstIndex(where: { $0.id == sound.id }) else {
            throw SoundStoreError.soundNotFound
        }
        var updated = sound
        updated.relativePath = sounds[index].relativePath
        var newSounds = sounds
        newSounds[index] = updated
        try persist(sounds: newSounds)
    }

    /// Removes the catalog entry. If no other entry shares its
    /// `relativePath`, the file is moved to the Trash (best-effort; a
    /// missing file is tolerated). Transaction order for delete is
    /// persist-first: catalog cleanup must succeed even if the trash
    /// operation can't (permissions, external drive unmounted, etc.).
    func delete(_ sound: Sound) throws {
        // Re-resolve by id: `sound` may be a struct the UI captured before a
        // concurrent move/rename, and its stale `relativePath` must never
        // drive which file gets trashed.
        guard let current = sounds.first(where: { $0.id == sound.id }) else { return }
        let isLastSharer = sounds.filter { $0.relativePath == current.relativePath }.count == 1
        var newSounds = sounds
        newSounds.removeAll { $0.id == current.id }
        try persist(sounds: newSounds)
        if isLastSharer {
            try? FileManager.default.trashItem(at: fileURL(for: current), resultingItemURL: nil)
        }
        refreshDurations()
        onDelete?(current)
    }

    func entries(sharing relativePath: String) -> [Sound] {
        sounds.filter { $0.relativePath == relativePath }
    }

    // MARK: - Scan

    /// One level deep: audio files on disk not yet in the catalog are added
    /// (`onImport` fires per addition); catalog entries whose file is gone
    /// are pruned (`onDelete` fires per entry, so hotkeys reset even when
    /// several entries shared the missing file).
    @discardableResult
    func scan() throws -> (added: Int, pruned: Int) {
        let fm = FileManager.default

        // A missing library folder means every file "looks" gone — pruning
        // here would wipe the whole catalog over an unmounted drive. Throw
        // instead; the caller surfaces the missing-folder banner.
        guard isDirectory(libraryFolder) else {
            throw SoundStoreError.libraryFolderMissing
        }

        var newSounds = sounds
        var prunedSounds: [Sound] = []
        newSounds.removeAll { sound in
            let missing = !fm.fileExists(atPath: fileURL(for: sound).path)
            if missing { prunedSounds.append(sound) }
            return missing
        }

        let knownPaths = Set(newSounds.map(\.relativePath))
        var addedSounds: [Sound] = []
        for relativePath in try discoverAudioFiles() where !knownPaths.contains(relativePath) {
            let name = URL(fileURLWithPath: relativePath).deletingPathExtension().lastPathComponent
            addedSounds.append(Sound(id: UUID(), name: name, relativePath: relativePath))
        }
        newSounds += addedSounds

        if !prunedSounds.isEmpty || !addedSounds.isEmpty {
            try persist(sounds: newSounds)
        }
        // Unconditional: groups derive from the filesystem, and a folder can
        // appear/vanish (Finder-side) without any catalog change at all.
        refreshGroups()
        refreshDurations()
        for sound in prunedSounds { onDelete?(sound) }
        for sound in addedSounds { onImport?(sound) }
        return (added: addedSounds.count, pruned: prunedSounds.count)
    }

    // MARK: - Groups (store-side ops pulled forward from Task 2 — see report)

    var ungroupedSounds: [Sound] {
        sounds.filter { !$0.relativePath.contains("/") }
    }

    func sounds(in group: SoundGroup) -> [Sound] {
        // Canonicalize to the on-disk-cased folder name first (APFS is
        // case-insensitive-but-preserving) so `sounds(in: SoundGroup(name:
        // "Rock"))` still matches entries stored under "rock/…".
        let prefix = "\(folderName(matching: group.name) ?? group.name)/"
        return sounds.filter { $0.relativePath.hasPrefix(prefix) }
    }

    /// Derives the group a sound belongs to from its `relativePath`. `nil`
    /// for root (ungrouped) sounds.
    func group(of sound: Sound) -> SoundGroup? {
        guard let slash = sound.relativePath.firstIndex(of: "/") else { return nil }
        return SoundGroup(name: String(sound.relativePath[..<slash]))
    }

    @discardableResult
    func createGroup(named name: String) throws -> SoundGroup {
        try validateGroupName(name)
        // APFS is case-insensitive-but-preserving by default: mkdir-ing
        // "rock" when "Rock" already exists on disk would silently succeed
        // while returning a SoundGroup whose name doesn't match the real
        // folder. Return the EXISTING on-disk-cased group instead of
        // minting a case-mismatched one.
        if let onDiskName = folderName(matching: name) {
            return SoundGroup(name: onDiskName)
        }
        try FileManager.default.createDirectory(
            at: libraryFolder.appendingPathComponent(name, isDirectory: true),
            withIntermediateDirectories: true)
        refreshGroups()
        return SoundGroup(name: name)
    }

    /// Renames the folder and rewrites `relativePath` for every entry that
    /// shared it (duplicates included), in one persist.
    func renameGroup(_ group: SoundGroup, to newName: String) throws {
        try validateGroupName(newName)
        guard groups.contains(where: { $0.name == group.name }) else {
            throw SoundStoreError.groupNotFound
        }
        let oldURL = libraryFolder.appendingPathComponent(group.name, isDirectory: true)
        let newURL = libraryFolder.appendingPathComponent(newName, isDirectory: true)
        try FileManager.default.moveItem(at: oldURL, to: newURL)

        let oldPrefix = "\(group.name)/"
        var newSounds = sounds
        for index in newSounds.indices where newSounds[index].relativePath.hasPrefix(oldPrefix) {
            let fileName = String(newSounds[index].relativePath.dropFirst(oldPrefix.count))
            newSounds[index].relativePath = "\(newName)/\(fileName)"
        }
        do {
            try persist(sounds: newSounds)
        } catch {
            try? FileManager.default.moveItem(at: newURL, to: oldURL)
            throw error
        }
        refreshGroups()
        refreshDurations()
    }

    /// Moves every file still inside the group folder to the library root
    /// (collision-suffixed), updates all affected entries, then removes the
    /// now-empty folder. Idempotent: deleting an already-gone group no-ops.
    func deleteGroup(_ group: SoundGroup) throws {
        guard groups.contains(where: { $0.name == group.name }) else { return }
        let folderURL = libraryFolder.appendingPathComponent(group.name, isDirectory: true)
        // Sorted for deterministic processing order (predictable partial-
        // failure behavior; also makes the reversal path testable).
        let uniquePaths = Set(sounds(in: group).map(\.relativePath)).sorted()
        let oldPrefix = "\(group.name)/"

        var movedPaths: [String: String] = [:] // old relativePath -> new relativePath
        func reverseMoves() {
            for (oldPath, newPath) in movedPaths {
                try? FileManager.default.moveItem(
                    at: libraryFolder.appendingPathComponent(newPath),
                    to: libraryFolder.appendingPathComponent(oldPath))
            }
        }
        // Multi-file transaction: if any move throws, put every file already
        // moved back into the group folder (best-effort) before rethrowing,
        // so disk stays consistent with the never-persisted catalog.
        do {
            for oldPath in uniquePaths {
                let sourceURL = libraryFolder.appendingPathComponent(oldPath)
                // A member whose source file is already gone (Finder
                // delete, external-drive hiccup, …) must not abort the
                // whole delete — skip it. Its entry is left with a dangling
                // relativePath; the next scan() prunes it.
                guard FileManager.default.fileExists(atPath: sourceURL.path) else { continue }
                let fileName = String(oldPath.dropFirst(oldPrefix.count))
                let base = (fileName as NSString).deletingPathExtension
                let ext = (fileName as NSString).pathExtension
                let newFileName = availableFileName(base: base, ext: ext, in: libraryFolder)
                try FileManager.default.moveItem(
                    at: sourceURL,
                    to: libraryFolder.appendingPathComponent(newFileName))
                movedPaths[oldPath] = newFileName
            }
        } catch {
            reverseMoves()
            throw error
        }

        var newSounds = sounds
        for index in newSounds.indices {
            if let newPath = movedPaths[newSounds[index].relativePath] {
                newSounds[index].relativePath = newPath
            }
        }
        do {
            try persist(sounds: newSounds)
        } catch {
            reverseMoves()
            throw error
        }
        // Every cataloged file has been moved out by this point, but the
        // folder may still hold Finder-added or otherwise-uncataloged
        // leftovers (a stray note, a non-audio file, …). Wiping those with
        // `removeItem` would be silent, unrecoverable data loss — only
        // remove the folder outright when nothing but hidden files remain;
        // otherwise send it to the Trash so the user can recover it.
        let remaining = try? FileManager.default.contentsOfDirectory(
            at: folderURL, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
        if let remaining, !remaining.isEmpty {
            try? FileManager.default.trashItem(at: folderURL, resultingItemURL: nil)
        } else {
            try? FileManager.default.removeItem(at: folderURL)
        }
        refreshGroups()
        refreshDurations()
    }

    /// Moves the sound's FILE to `group` (nil = library root), updating
    /// every entry that shares its `relativePath`. No-op if already there.
    ///
    /// Re-resolves the CURRENT catalog entry by `sound.id` before acting
    /// instead of trusting `sound`'s fields: a struct the UI captured
    /// earlier (e.g. before a drag-drop callback runs) can be stale by the
    /// time this executes — most concretely, two duplicate entries sharing
    /// one file where the first move already relocated both, and the
    /// second call arrives with a pre-move struct. Driving the file op off
    /// stale data there would try to move an already-moved (or already-
    /// nonexistent) source file. `group` is similarly canonicalized to the
    /// on-disk folder name (case-insensitive APFS — see `folderName(matching:)`).
    func move(_ sound: Sound, toGroup group: SoundGroup?) throws {
        guard let current = sounds.first(where: { $0.id == sound.id }) else {
            throw SoundStoreError.soundNotFound
        }
        var resolvedGroup = group
        if let group {
            guard let onDiskName = folderName(matching: group.name) else {
                throw SoundStoreError.groupNotFound
            }
            resolvedGroup = SoundGroup(name: onDiskName)
        }
        let currentDir = (current.relativePath as NSString).deletingLastPathComponent
        let targetDirName = resolvedGroup?.name ?? ""
        if currentDir.caseInsensitiveCompare(targetDirName) == .orderedSame { return }

        let fileName = (current.relativePath as NSString).lastPathComponent
        let base = (fileName as NSString).deletingPathExtension
        let ext = (fileName as NSString).pathExtension
        let targetDirectory = resolvedGroup.map { libraryFolder.appendingPathComponent($0.name, isDirectory: true) } ?? libraryFolder
        let newFileName = availableFileName(base: base, ext: ext, in: targetDirectory)
        let newRelativePath = resolvedGroup.map { "\($0.name)/\(newFileName)" } ?? newFileName

        let sourceURL = fileURL(for: current)
        let destinationURL = targetDirectory.appendingPathComponent(newFileName)
        try FileManager.default.moveItem(at: sourceURL, to: destinationURL)

        let sharedPath = current.relativePath
        var newSounds = sounds
        for index in newSounds.indices where newSounds[index].relativePath == sharedPath {
            newSounds[index].relativePath = newRelativePath
        }
        do {
            try persist(sounds: newSounds)
        } catch {
            try? FileManager.default.moveItem(at: destinationURL, to: sourceURL)
            throw error
        }
        refreshGroups()
        refreshDurations()
    }

    // MARK: - Private

    /// First available `base.ext` (or `base-2.ext`, `base-3.ext`, …) inside
    /// `directory`. Shared by import/move/deleteGroup collision handling.
    private func availableFileName(base: String, ext: String, in directory: URL) -> String {
        func name(_ suffix: String) -> String { ext.isEmpty ? "\(base)\(suffix)" : "\(base)\(suffix).\(ext)" }
        var candidate = name("")
        var counter = 1
        while FileManager.default.fileExists(atPath: directory.appendingPathComponent(candidate).path) {
            counter += 1
            candidate = name("-\(counter)")
        }
        return candidate
    }

    /// Rejects empty/whitespace-only names, names starting with "." (would
    /// create a hidden folder invisible to `refreshGroups()`'s
    /// `.skipsHiddenFiles` scan), and names containing "/" or ":" (path
    /// separators — "/" nests, and Finder maps ":" to "/" on HFS+ APIs).
    private func validateGroupName(_ name: String) throws {
        if name.contains("/") || name.contains(":") {
            throw SoundStoreError.invalidGroupName
        }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed.hasPrefix(".") {
            throw SoundStoreError.invalidGroupName
        }
    }

    /// Sanitizes a v2 group name so it always passes `validateGroupName`:
    /// "/" and ":" (folder-name-hostile — see `validateGroupName`) become
    /// "-", then leading dots and surrounding whitespace are stripped
    /// INTERLEAVED until stable — a single trim-then-dot-strip pass would
    /// turn ". .Foo" into ".Foo", a hidden folder `refreshGroups()` skips.
    /// An empty result falls back to "Group".
    private func sanitizeGroupName(_ name: String) -> String {
        var sanitized = name
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
        while true {
            let trimmed = sanitized.trimmingCharacters(in: .whitespacesAndNewlines)
            let dotless = String(trimmed.drop(while: { $0 == "." }))
            if dotless == sanitized { break }
            sanitized = dotless
        }
        return sanitized.isEmpty ? "Group" : sanitized
    }

    /// Case-insensitive lookup of the ON-DISK folder name matching `name`
    /// (APFS is typically case-insensitive-but-preserving by default, so
    /// "Rock" and "rock" must resolve to the same group folder). Returns
    /// the on-disk-cased name from `groups` (kept current by
    /// `refreshGroups()`), or `nil` when no folder matches yet.
    private func folderName(matching name: String) -> String? {
        groups.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame })?.name
    }

    private func standardizedPath(_ url: URL) -> String {
        url.standardizedFileURL.resolvingSymlinksInPath().path
    }

    private func isAlreadyInLibrary(_ url: URL) -> Bool {
        standardizedPath(url).hasPrefix(standardizedPath(libraryFolder) + "/")
    }

    /// Precondition: `isAlreadyInLibrary(url)` is true.
    private func relativePath(of url: URL) -> String {
        String(standardizedPath(url).dropFirst(standardizedPath(libraryFolder).count + 1))
    }

    /// Audio files one level deep under `libraryFolder` (root + first-level
    /// subdirectories), returned as relative paths. Hidden files/dirs and
    /// deeper nesting are ignored.
    private func discoverAudioFiles() throws -> [String] {
        let fm = FileManager.default
        let rootContents = try fm.contentsOfDirectory(
            at: libraryFolder, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])
        var results: [String] = []
        for entry in rootContents {
            if isDirectory(entry) {
                let groupName = entry.lastPathComponent
                let subContents = (try? fm.contentsOfDirectory(
                    at: entry, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
                for file in subContents where !isDirectory(file) && audioExtensions.contains(file.pathExtension.lowercased()) {
                    results.append("\(groupName)/\(file.lastPathComponent)")
                }
            } else if audioExtensions.contains(entry.pathExtension.lowercased()) {
                results.append(entry.lastPathComponent)
            }
        }
        return results
    }

    private func isDirectory(_ url: URL) -> Bool {
        var isDir: ObjCBool = false
        FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir)
        return isDir.boolValue
    }

    /// Groups = first-level subdirectories of the library folder, hidden
    /// ignored, alphabetical. Empty folders are valid (empty pads).
    private func refreshGroups() {
        let fm = FileManager.default
        guard let contents = try? fm.contentsOfDirectory(
            at: libraryFolder, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])
        else {
            groups = []
            return
        }
        let names = contents.filter(isDirectory).map(\.lastPathComponent)
        groups = names.sorted { $0.localizedStandardCompare($1) == .orderedAscending }.map { SoundGroup(name: $0) }
    }

    private func load() throws {
        guard FileManager.default.fileExists(atPath: catalogURL.path) else { return }
        let data = try Data(contentsOf: catalogURL)
        if let library = try? JSONDecoder().decode(LibraryV3.self, from: data), library.version == 3 {
            sounds = library.sounds
            return
        }
        // v2 `{sounds, groups}` and v1 bare `[Sound]` catalogs are real user
        // libraries — quarantining them would be data loss, so they're
        // migrated in place instead. `migrateLegacyCatalog` only returns
        // `false` when the structurally-legacy JSON doesn't actually decode
        // as either shape (i.e. it's corrupt), in which case we fall through
        // to the quarantine path below like any other unreadable catalog.
        if isLegacyCatalog(data) {
            do {
                if try migrateLegacyCatalog(data) { return }
            } catch {
                // Migration failed mid-persist (already-moved files were
                // reversed best-effort). Rethrowing would crash-loop the app
                // via AppState's fatalError, so adopt empty for THIS run and
                // leave the legacy catalog file untouched — the next launch
                // retries the migration.
                Log.persistence.error("migration failed; legacy catalog left in place for retry next launch: \(error.localizedDescription, privacy: .public)")
                legacyMigrationPending = true
                sounds = []
                return
            }
        }
        // Corrupt/incompatible catalog: quarantine it and start fresh rather
        // than bricking launch with a fatalError upstream.
        let quarantineURL = catalogDirectory.appendingPathComponent("library.json.corrupt-\(UUID().uuidString)")
        try? FileManager.default.moveItem(at: catalogURL, to: quarantineURL)
        sounds = []
    }

    /// Migrates a v2 (`{sounds, groups}`) or v1 (bare `[Sound]`) catalog into
    /// v3: for each legacy sound, MOVES its file from the old media dir
    /// (`catalogDirectory/Sounds/`) into the library folder — root, or a
    /// sanitized `groupName/` subfolder when the sound's id appears in a
    /// group's `soundIDs` (v1 has no groups, so everything lands at root).
    /// Collisions get the store's usual `-2`, `-3`… suffix. A missing source
    /// file first probes the intended destination for an adoptable file
    /// (crash-resume after a killed prior run); only if that's also absent
    /// is the entry dropped (logged, id recorded in
    /// `migrationDroppedSoundIDs`) without failing the whole migration.
    /// On success: persists v3 and removes the old `Sounds/` dir if it's now
    /// empty. Returns `false` (no mutation, nothing persisted) when the data
    /// doesn't actually decode as v2 or v1 despite looking legacy-shaped —
    /// the caller treats that as corruption and quarantines it.
    private func migrateLegacyCatalog(_ data: Data) throws -> Bool {
        let decoder = JSONDecoder()
        let legacySounds: [Sound]
        let legacyGroups: [LegacyGroup]
        if let v2 = try? decoder.decode(LibraryV2.self, from: data) {
            legacySounds = v2.sounds
            legacyGroups = v2.groups
        } else if let v1 = try? decoder.decode([Sound].self, from: data) {
            legacySounds = v1
            legacyGroups = []
        } else {
            return false
        }

        // First group containing a sound's id wins (legacy data shouldn't
        // have a sound in two groups, but this keeps the mapping total).
        var groupNameForSoundID: [UUID: String] = [:]
        for group in legacyGroups {
            let sanitized = sanitizeGroupName(group.name)
            for soundID in group.soundIDs where groupNameForSoundID[soundID] == nil {
                groupNameForSoundID[soundID] = sanitized
            }
        }

        let fm = FileManager.default
        let oldSoundsDir = catalogDirectory.appendingPathComponent("Sounds", isDirectory: true)

        // Migration MOVES files into the library folder — an app-initiated
        // write, so (like `setLibraryFolder`) it creates the folder itself;
        // `init` no longer does. Throwing here lands in `load()`'s catch:
        // the legacy catalog stays in place and migration retries next
        // launch — better than dropping every entry on failed moves.
        try fm.createDirectory(at: libraryFolder, withIntermediateDirectories: true)

        var migratedSounds: [Sound] = []
        var movedFiles: [(from: URL, to: URL)] = []
        var droppedIDs: [UUID] = []
        for legacySound in legacySounds {
            // `relativePath` here is the bare legacy filename — see the
            // `LibraryV2` doc comment above.
            let sourceFileName = legacySound.relativePath
            let sourceURL = oldSoundsDir.appendingPathComponent(sourceFileName)
            let groupName = groupNameForSoundID[legacySound.id]

            guard fm.fileExists(atPath: sourceURL.path) else {
                // Crash-resume: a previous migration run may have MOVED this
                // file to its destination and been killed before persisting
                // v3 — the source is gone but the file (and its metadata's
                // validity) isn't. Adopt a file already sitting at the
                // intended destination instead of dropping the entry.
                // Residual edge: a prior run that had to collision-suffix
                // the destination name won't be re-matched here (only the
                // unsuffixed name is probed) — that entry is still dropped;
                // acceptable for a one-time migration, and logged below.
                let adoptedRelativePath = groupName.map { "\($0)/\(sourceFileName)" } ?? sourceFileName
                if fm.fileExists(atPath: libraryFolder.appendingPathComponent(adoptedRelativePath).path) {
                    var migrated = legacySound
                    migrated.relativePath = adoptedRelativePath
                    migratedSounds.append(migrated)
                    Log.persistence.info("migration: adopted already-moved file for id=\(legacySound.id, privacy: .public) at \(adoptedRelativePath, privacy: .public)")
                } else {
                    Log.persistence.error("migration: dropping sound id=\(legacySound.id, privacy: .public) — source file missing: \(sourceFileName, privacy: .public) (no adoptable file at destination; a collision-suffixed prior move would not be re-matched)")
                    droppedIDs.append(legacySound.id)
                }
                continue
            }

            let destinationDirectory = groupName.map { libraryFolder.appendingPathComponent($0, isDirectory: true) } ?? libraryFolder
            if let groupName {
                do {
                    try fm.createDirectory(at: destinationDirectory, withIntermediateDirectories: true)
                } catch {
                    Log.persistence.error("migration: dropping sound id=\(legacySound.id, privacy: .public) — could not create group folder \(groupName, privacy: .public): \(error.localizedDescription, privacy: .public)")
                    droppedIDs.append(legacySound.id)
                    continue
                }
            }

            let base = sourceURL.deletingPathExtension().lastPathComponent
            let ext = sourceURL.pathExtension
            let newFileName = availableFileName(base: base, ext: ext, in: destinationDirectory)
            let destinationURL = destinationDirectory.appendingPathComponent(newFileName)
            do {
                try fm.moveItem(at: sourceURL, to: destinationURL)
            } catch {
                Log.persistence.error("migration: dropping sound id=\(legacySound.id, privacy: .public) — move failed: \(error.localizedDescription, privacy: .public)")
                droppedIDs.append(legacySound.id)
                continue
            }
            movedFiles.append((from: sourceURL, to: destinationURL))

            var migrated = legacySound
            migrated.relativePath = groupName.map { "\($0)/\(newFileName)" } ?? newFileName
            migratedSounds.append(migrated)
        }

        do {
            try persist(sounds: migratedSounds)
        } catch {
            // Transaction order per Global Constraints: file ops first, then
            // persist; on persist failure reverse the file ops best-effort.
            for moved in movedFiles.reversed() {
                try? fm.moveItem(at: moved.to, to: moved.from)
            }
            throw error
        }
        // Only after a successful persist: drops from a failed (reversed)
        // migration attempt aren't real drops — the next launch retries.
        migrationDroppedSoundIDs = droppedIDs

        if let remaining = try? fm.contentsOfDirectory(atPath: oldSoundsDir.path), remaining.isEmpty {
            try? fm.removeItem(at: oldSoundsDir)
        }
        return true
    }

    /// v2 catalogs decode as `{"sounds": [...], "groups": [...]}`; v1 as a
    /// bare `[Sound]` array. Both are detected structurally (not via the
    /// `Sound`/`Library` Decodable types, which are v3-shaped) so a legacy
    /// catalog is recognized even if its sound entries fail to decode.
    private func isLegacyCatalog(_ data: Data) -> Bool {
        if let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any], object["sounds"] != nil {
            return true
        }
        if (try? JSONSerialization.jsonObject(with: data)) is [Any] {
            return true
        }
        return false
    }

    private func persist(sounds newSounds: [Sound]) throws {
        // See `legacyMigrationPending`'s doc comment: writing now would
        // clobber the legacy catalog file left in place for next launch's
        // migration retry.
        if legacyMigrationPending {
            throw SoundStoreError.migrationPending
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let library = LibraryV3(version: 3, sounds: newSounds)
        try encoder.encode(library).write(to: catalogURL, options: .atomic)
        sounds = newSounds
    }
}
