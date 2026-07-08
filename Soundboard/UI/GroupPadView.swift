import SwiftUI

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

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "square.stack.3d.up.fill")
                .font(.system(size: 28))
                .foregroundStyle(Theme.emberGradient)
            Text(group.name)
                .font(.callout)
                .lineLimit(2)
                .multilineTextAlignment(.center)
            Text("\(group.soundIDs.count) sounds")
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
                        .strokeBorder(dropTargeted ? AnyShapeStyle(Theme.emberGradient)
                                                   : AnyShapeStyle(Theme.tileBorder),
                                      lineWidth: dropTargeted ? 2 : 1)
                )
        )
        .popover(isPresented: $showPopover, arrowEdge: .bottom) {
            GroupPopoverView(groupID: group.id,
                             targets: sheetTargets.dismissingPopoverFirst($showPopover))
                .environmentObject(appState)
        }
        .dropDestination(for: String.self) { items, _ in
            guard let raw = items.first, let soundID = UUID(uuidString: raw) else { return false }
            do { try appState.store.move(soundID, toGroup: group.id); return true }
            catch { appState.showToast("Couldn't move sound into \(group.name)."); return false }
        } isTargeted: { dropTargeted = $0 }
        .contextMenu {
            Button("Rename…") { renameText = group.name; showRename = true }
            Divider()
            Button("Delete Group", role: .destructive) {
                do { try appState.store.deleteGroup(group.id) }
                catch { appState.showToast("Couldn't delete group.") }
            }
        }
        .alert("Rename Group", isPresented: $showRename) {
            TextField("Name", text: $renameText)
            Button("Rename") {
                let name = renameText.trimmingCharacters(in: .whitespaces)
                if !name.isEmpty { try? appState.store.renameGroup(group.id, to: name) }
            }
            Button("Cancel", role: .cancel) {}
        }
    }
}
