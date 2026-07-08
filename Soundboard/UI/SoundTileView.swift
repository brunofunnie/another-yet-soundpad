import SwiftUI

struct SoundTileView: View {
    let sound: Sound
    let isPlaying: Bool
    let onPlay: () -> Void
    let onStop: () -> Void
    let onTrim: () -> Void
    let onHotkey: () -> Void
    let onRename: () -> Void
    let onDelete: () -> Void

    var body: some View {
        Button(action: onPlay) {
            VStack(spacing: 8) {
                Image(systemName: isPlaying ? "speaker.wave.3.fill" : "play.circle")
                    .font(.system(size: 28))
                Text(sound.name)
                    .font(.callout)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, minHeight: 90)
            .padding(8)
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(isPlaying ? Color.accentColor.opacity(0.35) : Color.secondary.opacity(0.12))
            )
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Trim…", action: onTrim)
            Button("Rename…", action: onRename)
            Button("Set Hotkey…", action: onHotkey)
            if isPlaying { Button("Stop", action: onStop) }
            Divider()
            Button("Delete", role: .destructive, action: onDelete)
        }
    }
}
