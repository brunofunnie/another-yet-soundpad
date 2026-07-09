import SwiftUI

/// First-launch tour of what the app does and how its file model works —
/// also replayable from Settings ("Show Onboarding"). Every way of leaving
/// the sheet (Skip, "Get Started", or the sheet's own close gesture) flips
/// `isPresented` false; the caller is responsible for persisting that as
/// "seen" via `onDismiss`.
struct OnboardingView: View {
    @Binding var isPresented: Bool
    @State private var page = 0

    private let pages: [OnboardingPage] = [
        OnboardingPage(
            symbol: "waveform.and.mic",
            title: "Voice + sounds, mixed for everyone else",
            lines: [
                "Your mic and your sound tiles get mixed together and sent to a virtual microphone.",
                "Discord, Zoom, OBS — anything that can pick a mic input — hears both.",
                "You hear your sounds through your own speakers too — your voice isn't echoed back to you."
            ]),
        OnboardingPage(
            symbol: "cable.connector",
            title: "One-time setup: BlackHole",
            lines: [
                "The virtual mic needs a free driver called BlackHole.",
                "Install it with “brew install blackhole-2ch”, or use the link in Settings.",
                "Then in Discord/Zoom, set your input device to “BlackHole 2ch”."
            ]),
        OnboardingPage(
            symbol: "folder",
            title: "Your sounds live on disk",
            lines: [
                "Importing a file MOVES it into your library folder — ~/Music/Soundpad by default, changeable in Settings.",
                "Renaming a tile only changes its label — the file on disk keeps its name.",
                "Add or remove files in Finder, then hit Rescan to pick up the changes."
            ]),
        OnboardingPage(
            symbol: "folder.fill.badge.plus",
            title: "Groups are folders. Duplicate is free.",
            lines: [
                "A group is just a folder inside your library — dragging a sound into it moves the file there.",
                "Duplicate makes a second tile pointing at the same file, so you can trim it differently without a second copy.",
                "Delete the last tile for a file and it goes to Trash — not gone for good."
            ]),
        OnboardingPage(
            symbol: "keyboard",
            title: "Trim, hotkeys, and a few dos & don'ts",
            lines: [
                "Trim a tile to play just part of a file; hover a tile for its own volume slider.",
                "Hotkeys fire globally, even when the app isn't focused — pick combos you won't hit by accident.",
                "Don't move or delete files in Finder without telling the app — hit Rescan afterward so it notices."
            ]),
    ]

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                Button("Skip") { dismiss() }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
            }
            .padding([.top, .trailing], 16)

            Spacer(minLength: 8)

            VStack(spacing: 20) {
                Image(systemName: pages[page].symbol)
                    .font(.system(size: 64))
                    .foregroundStyle(Theme.emberGradient)
                Text(pages[page].title)
                    .font(.title2.bold())
                    .multilineTextAlignment(.center)
                VStack(spacing: 8) {
                    ForEach(pages[page].lines, id: \.self) { line in
                        Text(line)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                }
                .frame(maxWidth: 420)
            }
            .padding(.horizontal, 32)

            Spacer(minLength: 8)

            HStack(spacing: 6) {
                ForEach(pages.indices, id: \.self) { i in
                    Circle()
                        .fill(i == page ? Theme.accent : Color.white.opacity(0.2))
                        .frame(width: 6, height: 6)
                }
            }
            .padding(.bottom, 16)

            HStack {
                Button("Back") { page -= 1 }
                    .opacity(page > 0 ? 1 : 0)
                    .disabled(page == 0)
                Spacer()
                Button(page == pages.count - 1 ? "Get Started" : "Next") {
                    if page == pages.count - 1 {
                        dismiss()
                    } else {
                        page += 1
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.accent)
                .keyboardShortcut(.defaultAction)
            }
            .padding([.horizontal, .bottom], 20)
        }
        .frame(width: 560, height: 480)
        .background(.ultraThinMaterial)
        .preferredColorScheme(.dark)
        // macOS Secure State Restoration can replay a previous session's
        // @State on relaunch — always start the tour from page 1.
        .onAppear { page = 0 }
    }

    private func dismiss() {
        isPresented = false
    }
}

private struct OnboardingPage {
    let symbol: String
    let title: String
    let lines: [String]
}
