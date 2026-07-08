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
        ZStack(alignment: .topTrailing) {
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
                    RoundedRectangle(cornerRadius: Theme.cornerRadius)
                        .fill(isPlaying ? AnyShapeStyle(Theme.emberGradient) : AnyShapeStyle(Theme.tileFill))
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: Theme.cornerRadius))
                        .overlay(RoundedRectangle(cornerRadius: Theme.cornerRadius).strokeBorder(Theme.tileBorder, lineWidth: 1))
                        .shadow(color: isPlaying ? Theme.accent.opacity(0.5) : .clear, radius: 12)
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

            if isPlaying {
                Button(action: onStop) {
                    Image(systemName: "stop.circle.fill")
                        .font(.system(size: 18))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, .black.opacity(0.55))
                        .shadow(color: .black.opacity(0.35), radius: 1.5)
                }
                .buttonStyle(.plain)
                .padding(6)
            }
        }
    }
}
