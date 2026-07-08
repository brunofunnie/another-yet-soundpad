import KeyboardShortcuts
import SwiftUI

struct HotkeyPopoverView: View {
    let sound: Sound

    var body: some View {
        VStack(spacing: 12) {
            Text("Global hotkey for “\(sound.name)”").font(.headline)
            KeyboardShortcuts.Recorder("Hotkey:", name: .sound(sound.id))
            Text("Works while any app is focused.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(20)
        .background(.ultraThinMaterial)
        .preferredColorScheme(.dark)
    }
}
