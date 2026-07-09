import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @EnvironmentObject var appState: AppState
    @AppStorage("inputDeviceUID") private var inputUID: String = ""
    @AppStorage("monitorDeviceUID") private var monitorUID: String = ""
    @AppStorage("virtualMicUID") private var virtualMicUID: String = ""
    @AppStorage("micVolume") private var micVolume: Double = 1.0
    @AppStorage("monitorVolume") private var monitorVolume: Double = 1.0
    @AppStorage("monitorMuted") private var monitorMuted: Bool = false
    @AppStorage("tilesPerRow") private var tilesPerRow = 4
    @State private var showFolderImporter = false

    var body: some View {
        Form {
            Section("Appearance") {
                Stepper("Tiles per row: \(tilesPerRow)", value: $tilesPerRow, in: 2...8)
            }
            Section("Library") {
                Text(appState.store.libraryFolder.path)
                    .font(.callout)
                    .lineLimit(1)
                    .truncationMode(.middle)
                HStack {
                    Button("Choose…") { showFolderImporter = true }
                    Button("Rescan") { appState.rescanLibrary() }
                    Spacer()
                    // "Show onboarding" replay button lands in Task 5, once
                    // OnboardingView exists.
                }
            }
            Section("Microphone") {
                Picker("Input device", selection: $inputUID) {
                    Text("System default").tag("")
                    ForEach(appState.deviceManager.inputDevices.filter { $0.uid != appState.selection.virtualMic?.uid }) { device in
                        Text(device.name).tag(device.uid)
                    }
                }
                Slider(value: $micVolume, in: 0...2) { Text("Mic volume") }
            }
            Section("Monitoring (what you hear)") {
                Picker("Output device", selection: $monitorUID) {
                    Text("System default").tag("")
                    ForEach(appState.deviceManager.outputDevices.filter { $0.uid != appState.selection.virtualMic?.uid }) { device in
                        Text(device.name).tag(device.uid)
                    }
                }
                Slider(value: $monitorVolume, in: 0...2) { Text("Monitor volume") }
                Toggle("Mute monitoring", isOn: $monitorMuted)
            }
            Section("Virtual microphone") {
                Picker("Virtual mic device", selection: $virtualMicUID) {
                    Text("Automatic (BlackHole)").tag("")
                    ForEach(appState.deviceManager.virtualMicCandidates) { device in
                        Text(device.name).tag(device.uid)
                    }
                }
                if let virtualMic = appState.selection.virtualMic {
                    Label("\(virtualMic.name) detected — select it as the microphone in Discord/Zoom.",
                          systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                } else {
                    Label("BlackHole not installed", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Link("Download BlackHole (free)",
                         destination: URL(string: "https://existential.audio/blackhole/")!)
                    Text("Or: brew install blackhole-2ch")
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                    Button("Check again") { appState.deviceManager.refresh() }
                }
            }
        }
        .formStyle(.grouped)
        // Tall enough that all five sections fit without inner scrolling,
        // even with the BlackHole install-guidance rows expanded.
        .frame(width: 440, height: 700)
        .fileImporter(isPresented: $showFolderImporter,
                      allowedContentTypes: [.folder]) { result in
            switch result {
            case .success(let url):
                appState.setLibraryFolder(url)
            case .failure(let error):
                appState.showToast("Couldn't choose folder: \(error.localizedDescription)")
            }
        }
        .onChange(of: inputUID) { appState.restartAudio() }
        .onChange(of: monitorUID) { appState.restartAudio() }
        .onChange(of: virtualMicUID) { appState.restartAudio() }
        .onChange(of: micVolume) { appState.mixerEngine.setMicVolume(Float(micVolume)) }
        .onChange(of: monitorVolume) { appState.monitorEngine.setVolume(Float(monitorVolume)) }
        .onChange(of: monitorMuted) { appState.monitorEngine.isMuted = monitorMuted }
    }
}
