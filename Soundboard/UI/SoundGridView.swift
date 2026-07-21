import SwiftUI
import UniformTypeIdentifiers

/// In-process drag bookkeeping so drop targets can resolve the dragged sound
/// SYNCHRONOUSLY instead of waiting on NSItemProvider's async XPC load (which
/// added a visible delay between the drop gesture and the animated move).
/// Set by the tile's `.onDrag`, consumed and cleared by whichever drop target
/// the drop lands on. When nil (drag originated outside the app), drop
/// handlers fall back to the async provider path.
@MainActor
enum DragContext {
    static var soundID: UUID?
}

struct SoundGridView: View {
    @EnvironmentObject var appState: AppState
    @AppStorage("tilesPerRow") private var tilesPerRow = 4
    @State private var trimTarget: Sound?
    @State private var hotkeyTarget: Sound?
    @State private var renameTarget: Sound?
    @State private var renameText = ""
    @State private var newGroupFor: Sound?
    @State private var newGroupName = ""
    @State private var showImporter = false
    @State private var searchQuery = ""

    private var sheetTargets: SoundTileSheetTargets {
        SoundTileSheetTargets(trimTarget: $trimTarget, hotkeyTarget: $hotkeyTarget,
                               renameTarget: $renameTarget, renameText: $renameText,
                               newGroupFor: $newGroupFor, newGroupName: $newGroupName)
    }

    /// Whether the trimmed search query is non-empty — the same emptiness
    /// test `SoundFilter.filtered` uses internally to decide "not
    /// searching", surfaced here so the view can pick which layout to show.
    private var isSearching: Bool {
        !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var gridColumns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 12), count: max(2, min(8, tilesPerRow)))
    }

    var body: some View {
        VStack(spacing: 0) {
            searchField
            ScrollView {
                if isSearching {
                    searchResults
                } else if appState.store.groups.isEmpty && appState.store.ungroupedSounds.isEmpty {
                    ContentUnavailableView(
                        "No sounds yet",
                        systemImage: "waveform.badge.plus",
                        description: Text("Drop audio files here or click Import."))
                        .padding(.top, 80)
                } else {
                    LazyVGrid(columns: gridColumns, spacing: 12) {
                        ForEach(appState.store.groups) { group in
                            GroupPadView(group: group, sheetTargets: sheetTargets)
                        }
                        ForEach(appState.store.ungroupedSounds) { sound in
                            soundTile(sound, inGroup: false, appState: appState, targets: sheetTargets)
                                .onDrop(of: [.plainText], isTargeted: nil) { providers in
                                    handleTileDrop(providers, onto: sound)
                                }
                        }
                    }
                    .padding(12)
                    .animation(.spring(duration: 0.3), value: appState.store.groups)
                    .animation(.spring(duration: 0.3), value: appState.store.ungroupedSounds.map(\.id))
                }
            }
        }
        .frame(minWidth: 480, minHeight: 360)
        // Background drop target: accepts imported audio files (as before)
        // AND a sound-id drag started from a group's popover, which removes
        // that sound from its group ("drag out to ungroup"). Tile and pad
        // `.onDrop(of: [.plainText])` handlers are nested inside this view
        // (inside the LazyVGrid) and hit-test first for any drop point over
        // their frame, so dropping directly on a tile/pad still creates or
        // joins a group — this handler only fires over empty grid
        // background, exactly like the URL-only handler it replaces.
        .onDrop(of: [.fileURL, .plainText], isTargeted: nil) { providers in
            handleBackgroundDrop(providers)
        }
        .fileImporter(isPresented: $showImporter,
                      allowedContentTypes: [.audio],
                      allowsMultipleSelection: true) { result in
            if case .success(let urls) = result { importFiles(urls) }
        }
        .toolbar {
            ToolbarItem {
                SettingsLink { Label("Settings", systemImage: "gear") }
            }
            ToolbarItem {
                Button("Rescan Library", systemImage: "arrow.clockwise") {
                    appState.rescanLibrary()
                }
            }
            ToolbarItem {
                Button("Import", systemImage: "plus") { showImporter = true }
            }
            ToolbarItem {
                Button("Stop All", systemImage: "stop.fill") { appState.player.stopAll() }
                    .disabled(appState.player.playingIDs.isEmpty)
            }
        }
        .modifier(SoundTileSheetsModifier(appState: appState, targets: sheetTargets))
        .onAppear {
            // All sheet/alert targets live here, so this is the one place
            // that can retract them all. ContentView invokes it right before
            // presenting the onboarding sheet (see AppState's doc comment).
            // Group-popover open state is per-GroupPadView @State and not
            // reachable from here, but popovers don't block sheet
            // presentation — setting any target from inside a popover
            // already auto-dismisses it (see SoundTileSheetTargets).
            appState.dismissActivePresentations = {
                trimTarget = nil
                hotkeyTarget = nil
                renameTarget = nil
                newGroupFor = nil
            }
        }
    }

    /// Ember-glass search field. Filtering is driven purely by
    /// `searchQuery`'s @State — `isSearching`/`searchResults` react to it,
    /// no separate submit action needed.
    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField("Search sounds", text: $searchQuery)
                .textFieldStyle(.plain)
            if !searchQuery.isEmpty {
                Button {
                    searchQuery = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(Theme.tileBorder, lineWidth: 1))
        .padding(.horizontal, 12)
        .padding(.top, 12)
        .padding(.bottom, 4)
    }

    /// While searching, group pads are hidden entirely and every sound
    /// (grouped + ungrouped) whose name matches flattens into one grid —
    /// user-confirmed design (see report). Tiles keep full functionality via
    /// the shared factory (play/volume/context menu/drag); `inGroup` is
    /// re-derived per sound so "Remove from Group" still only shows for
    /// sounds that actually have a group. Each tile carries the same
    /// `.onDrop` as the main grid's tiles — without it, a tile→tile drop
    /// would fall through to the background handler, which UNGROUPS the
    /// dragged sound instead of creating a group.
    @ViewBuilder
    private var searchResults: some View {
        let matches = SoundFilter.filtered(appState.store.sounds, query: searchQuery)
        if matches.isEmpty {
            Text("No sounds match")
                .font(.callout)
                .foregroundStyle(.secondary)
                .padding(.top, 60)
        } else {
            LazyVGrid(columns: gridColumns, spacing: 12) {
                ForEach(matches) { sound in
                    let group = appState.store.group(of: sound)
                    soundTile(sound, inGroup: group != nil,
                              appState: appState, targets: sheetTargets,
                              groupBadge: group?.name)
                        .onDrop(of: [.plainText], isTargeted: nil) { providers in
                            handleTileDrop(providers, onto: sound)
                        }
                }
            }
            .padding(12)
            .animation(.spring(duration: 0.3), value: matches.map(\.id))
        }
    }

    private func importFiles(_ urls: [URL]) {
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do { try appState.store.importSound(from: url, toGroup: nil) }
            catch { appState.showToast("Couldn't import \(url.lastPathComponent).") }
        }
    }

    /// Tile→tile drop: dropping one sound onto an ungrouped tile creates a
    /// group containing both. Resolves the dragged sound synchronously via
    /// `DragContext` when the drag started in-app (no XPC wait, animation
    /// starts immediately); falls back to the async provider load only for
    /// external plain-text drags.
    ///
    /// `DragContext.soundID` can go stale: it's set by `.onDrag` and only
    /// cleared by whichever drop target consumes it, so a drag that never
    /// lands on a recognized target leaves it set. A LATER, unrelated
    /// Finder file drop landing here must not be misread as that stale
    /// in-app drag — a provider carrying `.fileURL` is unambiguous proof
    /// this drop is a real file drop, so it takes priority and clears the
    /// stale context instead of trusting it.
    private func handleTileDrop(_ providers: [NSItemProvider], onto target: Sound) -> Bool {
        let isFileDrop = providers.contains(where: { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) })
        if isFileDrop {
            DragContext.soundID = nil
        } else if let droppedID = DragContext.soundID {
            DragContext.soundID = nil
            return createGroupByDrop(target: target, droppedID: droppedID)
        }
        guard !isFileDrop, let provider = providers.first(where: { $0.canLoadObject(ofClass: String.self) }) else {
            return false
        }
        _ = provider.loadObject(ofClass: String.self) { text, _ in
            guard let text, let droppedID = UUID(uuidString: text) else { return }
            Task { @MainActor in _ = createGroupByDrop(target: target, droppedID: droppedID) }
        }
        return true
    }

    private func createGroupByDrop(target: Sound, droppedID: UUID) -> Bool {
        guard droppedID != target.id,
              let dropped = appState.store.sounds.first(where: { $0.id == droppedID }) else { return false }
        do {
            let group = try appState.store.createGroup(named: nextGroupName(for: appState))
            do {
                try withAnimation(.spring(duration: 0.3)) {
                    try appState.store.move(target, toGroup: group)
                    try appState.store.move(dropped, toGroup: group)
                }
            } catch {
                // A move failed after the folder was created — leave no
                // orphaned empty group behind (best-effort; a failure here
                // just means the folder lingers, which Rescan will surface).
                try? appState.store.deleteGroup(group)
                throw error
            }
            return true
        } catch {
            appState.showToast("Couldn't create group.")
            return false
        }
    }

    /// Handles the background `.onDrop`. An in-app tile drag is resolved
    /// synchronously through `DragContext` (ungroup, animated immediately).
    /// Otherwise each provider is either a Finder file (imported, unchanged
    /// behavior) or an external plain-text sound-id string. `NSItemProvider`
    /// loading completes asynchronously on an arbitrary queue, so those
    /// completions hop back to the main actor before touching
    /// `appState.store`.
    ///
    /// `DragContext.soundID` can be stale (see `handleTileDrop`'s doc
    /// comment) — a provider carrying `.fileURL` proves this drop is a
    /// genuine Finder file drop, so that takes priority over trusting a
    /// leftover in-app id.
    private func handleBackgroundDrop(_ providers: [NSItemProvider]) -> Bool {
        let isFileDrop = providers.contains(where: { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) })
        if isFileDrop {
            DragContext.soundID = nil
        } else if let soundID = DragContext.soundID {
            DragContext.soundID = nil
            handleUngroupDrop(soundID: soundID)
            return true
        }
        var handled = false
        for provider in providers {
            if provider.canLoadObject(ofClass: URL.self) {
                handled = true
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    guard let url else { return }
                    Task { @MainActor in importFiles([url]) }
                }
            } else if provider.canLoadObject(ofClass: String.self) {
                handled = true
                _ = provider.loadObject(ofClass: String.self) { text, _ in
                    guard let text, let soundID = UUID(uuidString: text) else { return }
                    Task { @MainActor in handleUngroupDrop(soundID: soundID) }
                }
            }
        }
        return handled
    }

    /// Removes a sound from its group when dragged from the group popover
    /// onto the grid background. No-ops (returns true, does nothing) if the
    /// id doesn't resolve to a real sound or the sound is already ungrouped.
    private func handleUngroupDrop(soundID: UUID) {
        guard let sound = appState.store.sounds.first(where: { $0.id == soundID }),
              appState.store.group(of: sound) != nil
        else { return }
        withAnimation(.spring(duration: 0.3)) {
            do { try appState.store.move(sound, toGroup: nil) }
            catch { appState.showToast("Couldn't remove sound from group.") }
        }
    }
}

/// Bundles the sheet/alert targets so `soundTile(...)` can wire a tile's
/// callbacks in one place. The backing `@State` and every presentation
/// modifier (`SoundTileSheetsModifier`) live ONLY on `SoundGridView` — the
/// persistent window root. Tiles inside a group popover receive the same
/// grid-owned targets (wrapped via `dismissingPopoverFirst(_:)`), never
/// their own copy: presenting a `.sheet`/`.alert` from inside an
/// NSPopover-backed `.popover` auto-dismisses the popover on macOS.
struct SoundTileSheetTargets {
    @Binding var trimTarget: Sound?
    @Binding var hotkeyTarget: Sound?
    @Binding var renameTarget: Sound?
    @Binding var renameText: String
    @Binding var newGroupFor: Sound?
    @Binding var newGroupName: String
}

extension SoundTileSheetTargets {
    /// Copy of the targets for use by tiles inside a group popover: setting
    /// any sheet/alert target first closes the popover, so the presentation
    /// (attached to `SoundGridView`) opens cleanly over the main window
    /// instead of fighting the popover's own dismissal.
    func dismissingPopoverFirst(_ showPopover: Binding<Bool>) -> SoundTileSheetTargets {
        func closing(_ binding: Binding<Sound?>) -> Binding<Sound?> {
            Binding(
                get: { binding.wrappedValue },
                set: { target in
                    if target != nil { showPopover.wrappedValue = false }
                    binding.wrappedValue = target
                })
        }
        return SoundTileSheetTargets(trimTarget: closing($trimTarget),
                                     hotkeyTarget: closing($hotkeyTarget),
                                     renameTarget: closing($renameTarget),
                                     renameText: $renameText,
                                     newGroupFor: closing($newGroupFor),
                                     newGroupName: $newGroupName)
    }
}

/// The single shared tile factory. Both `SoundGridView` (ungrouped tiles)
/// and `GroupPopoverView` (tiles inside a group) call this instead of each
/// constructing `SoundTileView` themselves, so the callback wiring exists
/// in exactly one place.
@MainActor
@ViewBuilder
func soundTile(_ sound: Sound, inGroup: Bool, appState: AppState, targets: SoundTileSheetTargets,
               groupBadge: String? = nil) -> some View {
    SoundTileView(
        sound: sound,
        isPlaying: appState.player.playingIDs.contains(sound.id),
        onPlay: { appState.player.trigger(sound) },
        onStop: { appState.player.stop(sound) },
        isPreviewing: appState.player.previewingSoundID == sound.id,
        onPreviewToggle: {
            if appState.player.previewingSoundID == sound.id {
                appState.player.stopPreview()
            } else {
                appState.player.preview(sound)
            }
        },
        onTrim: { targets.trimTarget = sound },
        onHotkey: { targets.hotkeyTarget = sound },
        onRename: { targets.renameTarget = sound; targets.renameText = sound.name },
        onDuplicate: {
            do { try appState.store.duplicate(sound) }
            catch { appState.showToast("Couldn't duplicate \(sound.name).") }
        },
        onDelete: {
            appState.player.stop(sound)
            try? appState.store.delete(sound)
        },
        onVolumeChange: { gain in
            var updated = sound
            updated.gain = gain
            do { try appState.store.update(updated) }
            catch { appState.showToast("Couldn't save volume for \(sound.name).") }
        },
        onMoveToGroup: { group in
            withAnimation(.spring(duration: 0.3)) {
                do { try appState.store.move(sound, toGroup: group) }
                catch { appState.showToast("Couldn't move \(sound.name).") }
            }
        },
        groupsProvider: { appState.store.groups },
        onNewGroup: { targets.newGroupFor = sound },
        isInGroup: inGroup,
        duration: appState.store.durations[sound.relativePath].map {
            SoundDisplay.effectiveDuration(full: $0, trimStart: sound.trimStart, trimEnd: sound.trimEnd)
        },
        groupBadge: groupBadge)
        // `.onDrag` instead of `.draggable`: records the dragged sound in
        // DragContext so in-app drop targets can act synchronously on drop,
        // while still exporting the id as plain text (same payload the old
        // `.draggable(String)` produced) for robustness/external targets.
        .onDrag {
            DragContext.soundID = sound.id
            return NSItemProvider(object: sound.id.uuidString as NSString)
        }
}

/// Rename-sound alert, new-group alert, and the trim/hotkey sheets.
/// Attached ONLY to `SoundGridView` (the window root); popover tiles reach
/// these same presentations through the grid-owned `SoundTileSheetTargets`.
struct SoundTileSheetsModifier: ViewModifier {
    let appState: AppState
    let targets: SoundTileSheetTargets

    func body(content: Content) -> some View {
        content
            .alert("Rename Sound", isPresented: Binding(
                get: { targets.renameTarget != nil },
                set: { if !$0 { targets.renameTarget = nil } })
            ) {
                TextField("Name", text: targets.$renameText)
                Button("Rename") { rename() }
                Button("Cancel", role: .cancel) {}
            }
            .alert("New Group", isPresented: Binding(
                get: { targets.newGroupFor != nil },
                set: { if !$0 { targets.newGroupFor = nil } })
            ) {
                TextField("Name", text: targets.$newGroupName)
                Button("Create") { createGroup() }
                Button("Cancel", role: .cancel) { targets.newGroupName = "" }
            }
            .modifier(TrimSheetModifier(target: targets.$trimTarget))
            .modifier(HotkeySheetModifier(target: targets.$hotkeyTarget))
    }

    private func rename() {
        guard var sound = targets.renameTarget else { return }
        sound.name = targets.renameText.trimmingCharacters(in: .whitespaces)
        if !sound.name.isEmpty { try? appState.store.update(sound) }
        targets.renameTarget = nil
    }

    private func createGroup() {
        guard let sound = targets.newGroupFor else { return }
        let trimmed = targets.newGroupName.trimmingCharacters(in: .whitespaces)
        let name = trimmed.isEmpty ? nextGroupName(for: appState) : trimmed
        withAnimation(.spring(duration: 0.3)) {
            do {
                let group = try appState.store.createGroup(named: name)
                do {
                    try appState.store.move(sound, toGroup: group)
                } catch {
                    // Same best-effort cleanup as the drag-created-group path:
                    // don't leave an orphaned empty group behind.
                    try? appState.store.deleteGroup(group)
                    throw error
                }
            }
            catch { appState.showToast("Couldn't create group.") }
        }
        targets.newGroupFor = nil
        targets.newGroupName = ""
    }
}

/// Generates a unique default group name ("Group N"), starting at
/// `groups.count + 1` and incrementing past any name already in use so two
/// quick group creations never collide (e.g. after deleting "Group 2").
@MainActor
func nextGroupName(for appState: AppState) -> String {
    var n = appState.store.groups.count + 1
    while appState.store.groups.contains(where: { $0.name == "Group \(n)" }) {
        n += 1
    }
    return "Group \(n)"
}

struct TrimSheetModifier: ViewModifier {
    @Binding var target: Sound?
    func body(content: Content) -> some View {
        content.sheet(item: $target) { sound in
            TrimEditorView(sound: sound)
        }
    }
}

struct HotkeySheetModifier: ViewModifier {
    @Binding var target: Sound?
    func body(content: Content) -> some View {
        content.sheet(item: $target) { sound in
            HotkeyPopoverView(sound: sound)
        }
    }
}
