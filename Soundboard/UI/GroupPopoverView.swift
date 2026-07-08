import SwiftUI

struct GroupPopoverView: View {
    @EnvironmentObject var appState: AppState
    let groupID: UUID
    @AppStorage("tilesPerRow") private var tilesPerRow = 4

    // Tiles inside the popover use the same shared `soundTile(...)` factory
    // as `SoundGridView`, wired to this view's own local sheet targets so
    // trim/hotkey/rename/new-group all keep working for tiles shown here.
    @State private var trimTarget: Sound?
    @State private var hotkeyTarget: Sound?
    @State private var renameTarget: Sound?
    @State private var renameText = ""
    @State private var newGroupFor: Sound?
    @State private var newGroupName = ""

    private var sheetTargets: SoundTileSheetTargets {
        SoundTileSheetTargets(trimTarget: $trimTarget, hotkeyTarget: $hotkeyTarget,
                               renameTarget: $renameTarget, renameText: $renameText,
                               newGroupFor: $newGroupFor, newGroupName: $newGroupName)
    }

    var body: some View {
        if let group = appState.store.groups.first(where: { $0.id == groupID }) {
            let columns = Array(repeating: GridItem(.flexible(), spacing: 10),
                                count: min(max(2, min(8, tilesPerRow)), 3))
            ScrollView {
                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(appState.store.sounds(in: group)) { sound in
                        soundTile(sound, inGroup: true, appState: appState, targets: sheetTargets)
                    }
                }
                .padding(12)
            }
            .frame(minWidth: 340, maxWidth: 480, minHeight: 120, maxHeight: 360)
            .background(.ultraThinMaterial)
            .modifier(SoundTileSheetsModifier(appState: appState, targets: sheetTargets))
        } else {
            Text("Group deleted").padding()
        }
    }
}
