import SwiftUI

struct ContentView: View {
    @EnvironmentObject var appState: AppState

    var body: some View {
        ZStack {
            VisualEffectBackground().ignoresSafeArea()
            VStack(spacing: 0) {
                StatusBanner()
                SoundGridView()
            }
        }
        .background(WindowAccessor())
        .overlay(alignment: .bottom) {
            if let toast = appState.toast {
                ToastView(message: toast)
                    .padding(.bottom, 16)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: appState.toast)
        .preferredColorScheme(.dark)
        .tint(Theme.accent)
    }
}
