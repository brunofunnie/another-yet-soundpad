import SwiftUI

struct GroupPopoverView: View {
    @EnvironmentObject var appState: AppState
    let groupName: String
    // Sheet/alert presentation state lives ONLY on SoundGridView (the
    // persistent window root) — presenting a .sheet/.alert from inside an
    // NSPopover-backed .popover auto-dismisses the popover on macOS and can
    // tear the presentation down. This view just forwards the grid-owned
    // targets into the shared tile factory; it owns no presentation state
    // and attaches no presentation modifiers.
    let targets: SoundTileSheetTargets
    @AppStorage("tilesPerRow") private var tilesPerRow = 4

    var body: some View {
        if let group = appState.store.groups.first(where: { $0.name == groupName }) {
            let columns = Array(repeating: GridItem(.flexible(), spacing: 10),
                                count: min(max(2, tilesPerRow), 3))
            let members = appState.store.sounds(in: group)
            ScrollView {
                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(members) { sound in
                        soundTile(sound, inGroup: true, appState: appState, targets: targets)
                    }
                }
                .padding(12)
                .animation(.spring(duration: 0.3), value: members.map(\.id))
            }
            .frame(minWidth: 340, maxWidth: 480, minHeight: 120, maxHeight: 360)
            .background(.ultraThinMaterial)
        } else {
            Text("Group deleted").padding()
        }
    }
}
