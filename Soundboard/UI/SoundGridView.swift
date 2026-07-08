import SwiftUI
import UniformTypeIdentifiers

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

    private var sheetTargets: SoundTileSheetTargets {
        SoundTileSheetTargets(trimTarget: $trimTarget, hotkeyTarget: $hotkeyTarget,
                               renameTarget: $renameTarget, renameText: $renameText,
                               newGroupFor: $newGroupFor, newGroupName: $newGroupName)
    }

    var body: some View {
        ScrollView {
            if appState.store.groups.isEmpty && appState.store.ungroupedSounds.isEmpty {
                ContentUnavailableView(
                    "No sounds yet",
                    systemImage: "waveform.badge.plus",
                    description: Text("Drop audio files here or click Import."))
                    .padding(.top, 80)
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: max(2, min(8, tilesPerRow))), spacing: 12) {
                    ForEach(appState.store.groups) { group in
                        GroupPadView(group: group, sheetTargets: sheetTargets)
                    }
                    ForEach(appState.store.ungroupedSounds) { sound in
                        soundTile(sound, inGroup: false, appState: appState, targets: sheetTargets)
                            .dropDestination(for: String.self) { items, _ in
                                guard let raw = items.first, let droppedID = UUID(uuidString: raw),
                                      droppedID != sound.id,
                                      appState.store.sounds.contains(where: { $0.id == droppedID })
                                else { return false }
                                do {
                                    try appState.store.createGroup(
                                        name: nextGroupName(for: appState),
                                        soundIDs: [sound.id, droppedID])
                                    return true
                                } catch {
                                    appState.showToast("Couldn't create group.")
                                    return false
                                }
                            }
                    }
                }
                .padding(12)
            }
        }
        .frame(minWidth: 480, minHeight: 360)
        .dropDestination(for: URL.self) { urls, _ in
            importFiles(urls)
            return true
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
                Button("Import", systemImage: "plus") { showImporter = true }
            }
            ToolbarItem {
                Button("Stop All", systemImage: "stop.fill") { appState.player.stopAll() }
                    .disabled(appState.player.playingIDs.isEmpty)
            }
        }
        .modifier(SoundTileSheetsModifier(appState: appState, targets: sheetTargets))
    }

    private func importFiles(_ urls: [URL]) {
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do { try appState.store.importSound(from: url) }
            catch { appState.showToast("Couldn't import \(url.lastPathComponent).") }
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
func soundTile(_ sound: Sound, inGroup: Bool, appState: AppState, targets: SoundTileSheetTargets) -> some View {
    SoundTileView(
        sound: sound,
        isPlaying: appState.player.playingIDs.contains(sound.id),
        onPlay: { appState.player.trigger(sound) },
        onStop: { appState.player.stop(sound) },
        onTrim: { targets.trimTarget = sound },
        onHotkey: { targets.hotkeyTarget = sound },
        onRename: { targets.renameTarget = sound; targets.renameText = sound.name },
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
        onMoveToGroup: { groupID in
            do { try appState.store.move(sound.id, toGroup: groupID) }
            catch { appState.showToast("Couldn't move \(sound.name).") }
        },
        groupsProvider: { appState.store.groups },
        onNewGroup: { targets.newGroupFor = sound },
        isInGroup: inGroup)
        .draggable(sound.id.uuidString)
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
        do { try appState.store.createGroup(name: name, soundIDs: [sound.id]) }
        catch { appState.showToast("Couldn't create group.") }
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
