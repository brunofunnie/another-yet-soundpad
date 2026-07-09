import SwiftUI
import UniformTypeIdentifiers

struct GroupPadView: View {
    @EnvironmentObject var appState: AppState
    let group: SoundGroup
    /// Grid-owned sheet/alert targets, threaded through to the popover's
    /// tiles. All tile sheet/alert presentation modifiers stay attached to
    /// SoundGridView (the window root) — presenting them from inside the
    /// popover would auto-dismiss it on macOS. See
    /// `SoundTileSheetTargets.dismissingPopoverFirst(_:)`.
    let sheetTargets: SoundTileSheetTargets

    @State private var showPopover = false
    @State private var showRename = false
    @State private var renameText = ""
    @State private var dropTargeted = false

    private var memberCount: Int {
        appState.store.sounds(in: group).count
    }

    /// True while any sound belonging to this group is currently playing —
    /// drives the ember glow so a playing sound tucked inside a collapsed
    /// group is still visible from the grid.
    private var isGroupPlaying: Bool {
        let memberIDs = Set(appState.store.sounds(in: group).map(\.id))
        return !memberIDs.isDisjoint(with: appState.player.playingIDs)
    }

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "square.stack.3d.up.fill")
                .font(.system(size: 28))
                .foregroundStyle(Theme.emberGradient)
            Text(group.name)
                .font(.callout)
                .lineLimit(2)
                .multilineTextAlignment(.center)
            Text(memberCount == 1 ? "1 sound" : "\(memberCount) sounds")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 90)
        .padding(8)
        .contentShape(RoundedRectangle(cornerRadius: Theme.cornerRadius))
        .onTapGesture { showPopover = true } // fires on mouse RELEASE
        .background(
            RoundedRectangle(cornerRadius: Theme.cornerRadius)
                .fill(Theme.tileFill)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: Theme.cornerRadius))
                .overlay(
                    RoundedRectangle(cornerRadius: Theme.cornerRadius)
                        .strokeBorder((dropTargeted || isGroupPlaying) ? AnyShapeStyle(Theme.emberGradient)
                                                   : AnyShapeStyle(Theme.tileBorder),
                                      lineWidth: (dropTargeted || isGroupPlaying) ? 2 : 1)
                )
                .shadow(color: isGroupPlaying ? Theme.accent.opacity(0.5) : .clear, radius: 12)
        )
        .popover(isPresented: $showPopover, arrowEdge: .bottom) {
            GroupPopoverView(groupName: group.name,
                             targets: sheetTargets.dismissingPopoverFirst($showPopover))
                .environmentObject(appState)
        }
        // `isTargeted: $dropTargeted` keeps driving the ember drop highlight,
        // same as the `.dropDestination` it replaces. An in-app tile drag is
        // resolved synchronously through `DragContext` so the move animates
        // the instant the drop lands; the async provider load is only the
        // fallback for external plain-text drags.
        //
        // `DragContext.soundID` can be stale (set by `.onDrag`, cleared only
        // by whichever drop target consumes it — a drag that never lands
        // anywhere leaves it set). A provider carrying `.fileURL` proves
        // THIS drop is a genuine Finder file drop, so it takes priority and
        // clears the stale context instead of misreading it as an in-app
        // sound drag.
        .onDrop(of: [.plainText], isTargeted: $dropTargeted) { providers in
            let isFileDrop = providers.contains(where: { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) })
            if isFileDrop {
                DragContext.soundID = nil
            } else if let soundID = DragContext.soundID {
                DragContext.soundID = nil
                return moveIntoGroup(soundID)
            }
            guard !isFileDrop, let provider = providers.first(where: { $0.canLoadObject(ofClass: String.self) }) else {
                return false
            }
            _ = provider.loadObject(ofClass: String.self) { text, _ in
                guard let text, let soundID = UUID(uuidString: text) else { return }
                Task { @MainActor in _ = moveIntoGroup(soundID) }
            }
            return true
        }
        .contextMenu {
            Button("Rename…") { renameText = group.name; showRename = true }
            Divider()
            Button("Delete Group", role: .destructive) {
                withAnimation(.spring(duration: 0.3)) {
                    do { try appState.store.deleteGroup(group) }
                    catch { appState.showToast("Couldn't delete group.") }
                }
            }
        }
        .alert("Rename Group", isPresented: $showRename) {
            TextField("Name", text: $renameText)
            Button("Rename") {
                let name = renameText.trimmingCharacters(in: .whitespaces)
                guard !name.isEmpty else { return }
                do { try appState.store.renameGroup(group, to: name) }
                catch { appState.showToast("Couldn't rename group.") }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func moveIntoGroup(_ soundID: UUID) -> Bool {
        guard let sound = appState.store.sounds.first(where: { $0.id == soundID }) else { return false }
        do {
            try withAnimation(.spring(duration: 0.3)) {
                try appState.store.move(sound, toGroup: group)
            }
            return true
        } catch {
            appState.showToast("Couldn't move sound into \(group.name).")
            return false
        }
    }
}
