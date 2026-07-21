import SwiftUI

struct SoundTileView: View {
    let sound: Sound
    let isPlaying: Bool
    let onPlay: () -> Void
    let onStop: () -> Void
    /// True while this tile's sound is auditioning on the monitor (tile
    /// preview button). Drives the button's icon + persistent visibility.
    let isPreviewing: Bool
    let onPreviewToggle: () -> Void
    let onTrim: () -> Void
    let onHotkey: () -> Void
    let onRename: () -> Void
    let onDuplicate: () -> Void
    let onDelete: () -> Void
    let onVolumeChange: (Float) -> Void
    let onMoveToGroup: ((SoundGroup?) -> Void)?
    let groupsProvider: () -> [SoundGroup]
    let onNewGroup: (() -> Void)?
    let isInGroup: Bool
    /// Effective (post-trim) duration in seconds, supplied by the factory
    /// from `store.durations[sound.relativePath]` + this sound's own
    /// trims — `nil` while the store hasn't read this file's header yet
    /// (durations load asynchronously), in which case nothing is shown.
    let duration: TimeInterval?
    /// Group name shown as a corner badge. Only supplied in search results,
    /// where the flat layout hides which sounds live inside a group.
    let groupBadge: String?

    @State private var isHovering = false
    @State private var volume: Double

    init(sound: Sound, isPlaying: Bool, onPlay: @escaping () -> Void, onStop: @escaping () -> Void,
         isPreviewing: Bool = false, onPreviewToggle: @escaping () -> Void = {},
         onTrim: @escaping () -> Void, onHotkey: @escaping () -> Void, onRename: @escaping () -> Void,
         onDuplicate: @escaping () -> Void, onDelete: @escaping () -> Void, onVolumeChange: @escaping (Float) -> Void,
         onMoveToGroup: ((SoundGroup?) -> Void)? = nil, groupsProvider: @escaping () -> [SoundGroup] = { [] },
         onNewGroup: (() -> Void)? = nil, isInGroup: Bool = false, duration: TimeInterval? = nil,
         groupBadge: String? = nil) {
        self.sound = sound
        self.isPlaying = isPlaying
        self.onPlay = onPlay
        self.onStop = onStop
        self.isPreviewing = isPreviewing
        self.onPreviewToggle = onPreviewToggle
        self.onTrim = onTrim
        self.onHotkey = onHotkey
        self.onRename = onRename
        self.onDuplicate = onDuplicate
        self.onDelete = onDelete
        self.onVolumeChange = onVolumeChange
        self.onMoveToGroup = onMoveToGroup
        self.groupsProvider = groupsProvider
        self.onNewGroup = onNewGroup
        self.isInGroup = isInGroup
        self.duration = duration
        self.groupBadge = groupBadge
        _volume = State(initialValue: Double(sound.gain))
    }

    /// Monitor-only audition toggle. A Button consumes the click, so it
    /// never falls through to the tile's play tap gesture.
    @ViewBuilder private var previewButton: some View {
        if isHovering || isPreviewing {
            Button(action: onPreviewToggle) {
                Image(systemName: isPreviewing ? "stop.fill" : "headphones")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(isPreviewing ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(.secondary))
            }
            .buttonStyle(.plain)
            .help(isPreviewing ? "Stop preview" : "Preview — only you hear it")
            .transition(.opacity)
        }
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            VStack(spacing: 8) {
                // Symmetric fixed-width slots keep the play icon visually
                // centered whether or not the preview button is showing.
                HStack(spacing: 6) {
                    Color.clear.frame(width: 24, height: 24)
                    Image(systemName: isPlaying ? "speaker.wave.3.fill" : "play.circle")
                        .font(.system(size: 28))
                    previewButton
                        .frame(width: 24, height: 24)
                }
                Text(sound.name)
                    .font(.callout)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                // Always rendered (single-space placeholder while the async
                // duration read hasn't landed) so the caption slot is
                // permanently reserved — the tile's natural height must not
                // jump when the value arrives, or differ between tiles whose
                // durations load at different times.
                Text(duration.map(SoundDisplay.formatDuration) ?? " ")
                    .font(.caption2)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, minHeight: 90)
            .padding(8)
            .contentShape(RoundedRectangle(cornerRadius: Theme.cornerRadius))
            .onTapGesture(perform: onPlay) // fires on mouse RELEASE

            // Floats over the tile's bottom edge — must not affect tile size.
            if isHovering {
                Slider(value: $volume, in: 0...2) { editing in
                    if !editing { onVolumeChange(Float(volume)) }
                }
                .controlSize(.mini)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(.ultraThinMaterial, in: Capsule())
                .padding(.horizontal, 8)
                .padding(.bottom, 5)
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
        .overlay(alignment: .topLeading) {
            // Membership badge for flat search results: which folder this
            // sound lives in ("none" = ungrouped tiles show nothing).
            if let groupBadge {
                HStack(spacing: 3) {
                    Image(systemName: "folder.fill")
                        .font(.system(size: 8))
                    Text(groupBadge)
                        .font(.caption2)
                        .lineLimit(1)
                }
                .foregroundStyle(Theme.accent)
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(Theme.tileBorder, lineWidth: 1))
                .padding(5)
                .allowsHitTesting(false)
            }
        }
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
            Button("Duplicate", action: onDuplicate)
            if isPlaying { Button("Stop", action: onStop) }
            if let onMoveToGroup {
                Menu("Move to Group") {
                    ForEach(groupsProvider()) { group in
                        Button(group.name) { onMoveToGroup(group) }
                    }
                    Divider()
                    Button("New Group…") { onNewGroup?() }
                    if isInGroup { Button("Remove from Group") { onMoveToGroup(nil) } }
                }
            }
            Divider()
            Button("Delete", role: .destructive, action: onDelete)
        }
    }
}
