import SwiftUI

@main
struct SoundboardApp: App {
    @StateObject private var appState = AppState()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(appState)
                .task { await appState.startAudio() }
        }
        Settings {
            SettingsView()
                .environmentObject(appState)
                .preferredColorScheme(.dark)
                .tint(Theme.accent)
        }
    }
}
