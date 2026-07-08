import SwiftUI

/// Persistent banner shown when the virtual-mic path can't work yet.
struct StatusBanner: View {
    @EnvironmentObject var appState: AppState

    var body: some View {
        if appState.deviceManager.blackHole == nil {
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
