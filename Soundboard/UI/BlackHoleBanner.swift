import SwiftUI

/// Persistent banner shown when something needs the user's attention.
/// Precedence (highest first, only one shown at a time): a missing library
/// folder beats the BlackHole-not-installed banner, which beats the
/// mic-permission-denied banner — no sounds can be found or played at all
/// until the folder problem is resolved, so it wins.
struct StatusBanner: View {
    @EnvironmentObject var appState: AppState

    var body: some View {
        if appState.libraryFolderMissing {
            banner(
                icon: "folder.badge.questionmark",
                text: "Library folder missing: \(appState.store.libraryFolder.path)",
                tint: .red
            ) {
                Button("Create") { appState.createMissingLibraryFolder() }
                // Simplest working path to the folder picker: SettingsLink
                // opens the Settings scene, whose new "Library" section
                // hosts the "Choose…" button (Task 4 doesn't add a second,
                // duplicate picker directly on the banner).
                SettingsLink { Text("Choose…") }
            }
        } else if appState.selection.virtualMic == nil {
            banner(
                icon: "exclamationmark.triangle.fill",
                text: "BlackHole is not installed — other apps can't hear your soundboard yet.",
                tint: .orange
            ) {
                Link("Get BlackHole", destination: URL(string: "https://existential.audio/blackhole/")!)
                Button("Check again") { appState.deviceManager.refresh() }
            }
        } else if appState.micPermissionDenied {
            banner(
                icon: "mic.slash.fill",
                text: "Microphone access denied — nothing will reach the virtual mic until access is granted.",
                tint: .red
            ) {
                Button("Open System Settings") {
                    let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")!
                    NSWorkspace.shared.open(url)
                }
            }
        }
    }

    @ViewBuilder
    private func banner(icon: String, text: String, tint: Color,
                        @ViewBuilder actions: () -> some View) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).foregroundStyle(tint)
            Text(text).font(.callout)
            Spacer()
            actions()
        }
        .padding(10)
        .background(tint.opacity(0.12))
    }
}
