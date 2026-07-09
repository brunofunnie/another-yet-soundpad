import SwiftUI

struct ContentView: View {
    @EnvironmentObject var appState: AppState
    @AppStorage("onboardingShown") private var onboardingShown = false
    @State private var showingOnboarding = false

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
        // First launch shows the onboarding sheet once; Settings' "Show
        // Onboarding" replay button flips appState.showOnboarding to show it
        // again later. Either path funnels through the same local
        // showingOnboarding flag so only one sheet can ever be in flight.
        .onAppear {
            if !onboardingShown { showingOnboarding = true }
        }
        .onChange(of: appState.showOnboarding) {
            if appState.showOnboarding { showingOnboarding = true }
        }
        .sheet(isPresented: $showingOnboarding, onDismiss: {
            onboardingShown = true
            appState.showOnboarding = false
        }) {
            OnboardingView(isPresented: $showingOnboarding)
        }
    }
}
