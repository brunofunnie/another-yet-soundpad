import SwiftUI
import UniformTypeIdentifiers

struct SoundGridView: View {
    @EnvironmentObject var appState: AppState
    @AppStorage("tilesPerRow") private var tilesPerRow = 4
    @State private var trimTarget: Sound?
    @State private var hotkeyTarget: Sound?
    @State private var renameTarget: Sound?
    @State private var renameText = ""
    @State private var showImporter = false

    var body: some View {
        ScrollView {
            if appState.store.sounds.isEmpty {
                ContentUnavailableView(
                    "No sounds yet",
                    systemImage: "waveform.badge.plus",
                    description: Text("Drop audio files here or click Import."))
                    .padding(.top, 80)
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: max(2, min(8, tilesPerRow))), spacing: 12) {
                    ForEach(appState.store.sounds) { sound in
                        SoundTileView(
                            sound: sound,
                            isPlaying: appState.player.playingIDs.contains(sound.id),
                            onPlay: { appState.player.trigger(sound) },
                            onStop: { appState.player.stop(sound) },
                            onTrim: { trimTarget = sound },
                            onHotkey: { hotkeyTarget = sound },
                            onRename: { renameTarget = sound; renameText = sound.name },
                            onDelete: { delete(sound) },
                            onVolumeChange: { gain in
                                var updated = sound
                                updated.gain = gain
                                do { try appState.store.update(updated) }
                                catch { appState.showToast("Couldn't save volume for \(sound.name).") }
                            })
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
        .alert("Rename Sound", isPresented: Binding(
            get: { renameTarget != nil },
            set: { if !$0 { renameTarget = nil } })
        ) {
            TextField("Name", text: $renameText)
            Button("Rename") { rename() }
            Button("Cancel", role: .cancel) {}
        }
        // Tasks 11 and 13 attach the trim sheet and hotkey popover to
        // trimTarget / hotkeyTarget here.
        .modifier(TrimSheetModifier(target: $trimTarget))
        .modifier(HotkeySheetModifier(target: $hotkeyTarget))
    }

    private func importFiles(_ urls: [URL]) {
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do { try appState.store.importSound(from: url) }
            catch { appState.showToast("Couldn't import \(url.lastPathComponent).") }
        }
    }

    private func rename() {
        guard var sound = renameTarget else { return }
        sound.name = renameText.trimmingCharacters(in: .whitespaces)
        if !sound.name.isEmpty { try? appState.store.update(sound) }
        renameTarget = nil
    }

    private func delete(_ sound: Sound) {
        appState.player.stop(sound)
        try? appState.store.delete(sound)
    }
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
