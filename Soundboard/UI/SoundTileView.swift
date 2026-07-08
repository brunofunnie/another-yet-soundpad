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
    let onVolumeChange: (Float) -> Void

    @State private var isHovering = false
    @State private var volume: Double

    init(sound: Sound, isPlaying: Bool, onPlay: @escaping () -> Void, onStop: @escaping () -> Void,
         onTrim: @escaping () -> Void, onHotkey: @escaping () -> Void, onRename: @escaping () -> Void,
         onDelete: @escaping () -> Void, onVolumeChange: @escaping (Float) -> Void) {
        self.sound = sound
        self.isPlaying = isPlaying
        self.onPlay = onPlay
        self.onStop = onStop
        self.onTrim = onTrim
        self.onHotkey = onHotkey
        self.onRename = onRename
        self.onDelete = onDelete
        self.onVolumeChange = onVolumeChange
        _volume = State(initialValue: Double(sound.gain))
    }

    var body: some View {
        ZStack(alignment: .bottom) {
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
            .padding(.bottom, isHovering ? 14 : 0)
            .contentShape(RoundedRectangle(cornerRadius: Theme.cornerRadius))
            .onTapGesture(perform: onPlay) // fires on mouse RELEASE

            if isHovering {
                Slider(value: $volume, in: 0...2) { editing in
                    if !editing { onVolumeChange(Float(volume)) }
                }
                .controlSize(.mini)
                .padding(.horizontal, 10)
                .padding(.bottom, 6)
                .transition(.opacity)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: Theme.cornerRadius)
                .fill(isPlaying ? AnyShapeStyle(Theme.emberGradient) : AnyShapeStyle(Theme.tileFill))
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: Theme.cornerRadius))
                .overlay(RoundedRectangle(cornerRadius: Theme.cornerRadius).strokeBorder(Theme.tileBorder, lineWidth: 1))
                .shadow(color: isPlaying ? Theme.accent.opacity(0.5) : .clear, radius: 12)
        )
        .overlay(alignment: .topTrailing) {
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
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.15)) { isHovering = hovering }
        }
        .onChange(of: sound.gain) { volume = Double(sound.gain) }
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
