import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var appState: AppState
    @AppStorage("inputDeviceUID") private var inputUID: String = ""
    @AppStorage("monitorDeviceUID") private var monitorUID: String = ""
    @AppStorage("micVolume") private var micVolume: Double = 1.0
    @AppStorage("monitorVolume") private var monitorVolume: Double = 1.0
    @AppStorage("monitorMuted") private var monitorMuted: Bool = false

    var body: some View {
        Form {
            Section("Microphone") {
                Picker("Input device", selection: $inputUID) {
                    Text("System default").tag("")
                    ForEach(appState.deviceManager.inputDevices) { device in
                        Text(device.name).tag(device.uid)
                    }
                }
                Slider(value: $micVolume, in: 0...2) { Text("Mic volume") }
            }
            Section("Monitoring (what you hear)") {
                Picker("Output device", selection: $monitorUID) {
                    Text("System default").tag("")
                    ForEach(appState.deviceManager.outputDevices) { device in
                        Text(device.name).tag(device.uid)
                    }
                }
                Slider(value: $monitorVolume, in: 0...2) { Text("Monitor volume") }
                Toggle("Mute monitoring", isOn: $monitorMuted)
            }
            Section("Virtual microphone") {
                if let blackHole = appState.deviceManager.blackHole {
                    Label("\(blackHole.name) detected — select it as the microphone in Discord/Zoom.",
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
        .frame(width: 420)
        .onChange(of: inputUID) { appState.restartAudio() }
        .onChange(of: monitorUID) { appState.restartAudio() }
        .onChange(of: micVolume) { appState.mixerEngine.setMicVolume(Float(micVolume)) }
        .onChange(of: monitorVolume) { appState.monitorEngine.setVolume(Float(monitorVolume)) }
        .onChange(of: monitorMuted) { appState.monitorEngine.isMuted = monitorMuted }
    }
}
