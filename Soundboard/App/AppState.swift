import AVFoundation
import Combine
import SwiftUI

@MainActor
final class AppState: ObservableObject {
    let store: SoundStore
    let deviceManager = AudioDeviceManager()
    let mixerEngine = MixerEngine()
    let monitorEngine = MonitorEngine()
    let player: SoundPlayer
    private(set) var hotkeyCenter: HotkeyCenter!

    @Published var toast: String?
    @Published var micPermissionDenied = false
    @Published private(set) var selection = AudioSelection()

    private var cancellables: Set<AnyCancellable> = []
    private var toastDismissTask: Task<Void, Never>?
    private var micPermissionResolved = false

    init(storeRoot: URL = SoundStore.defaultRoot()) {
        do {
            store = try SoundStore(rootURL: storeRoot)
        } catch {
            fatalError("Cannot create library directory: \(error)")
        }
        player = SoundPlayer(mixerOutput: mixerEngine, monitorOutput: monitorEngine, store: store)
        player.onError = { [weak self] message in self?.showToast(message) }

        // Nested ObservableObjects don't publish through @EnvironmentObject —
        // forward their change signals so views observing AppState re-render.
        store.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        player.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        deviceManager.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)

        // Hot-plug / device-list changes: re-resolve and restart engines if
        // the effective selection changed (e.g. selected mic unplugged).
        deviceManager.$devices
            .dropFirst()
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self else { return }
                let newSelection = self.resolveSelection()
                if newSelection != self.selection {
                    self.showToast("Audio devices changed — reconnecting.")
                    self.restartAudio()
                }
            }
            .store(in: &cancellables)

        hotkeyCenter = HotkeyCenter(store: store, player: player)
        hotkeyCenter.registerAll()
    }

    func startAudio() async {
        let granted = await requestMicAccess()
        micPermissionDenied = !granted
        micPermissionResolved = true
        restartAudio()
    }

    /// (Re)binds both engines to the currently resolved devices.
    /// Volumes are stored as Double because Settings writes them via @AppStorage.
    /// Each engine start gets one automatic retry before surfacing the error.
    func restartAudio() {
        selection = resolveSelection()
        let defaults = UserDefaults.standard

        if let monitor = selection.monitorOutput {
            monitorEngine.setVolume(Float(defaults.object(forKey: "monitorVolume") as? Double ?? 1.0))
            monitorEngine.isMuted = defaults.bool(forKey: "monitorMuted")
            startWithRetry("Monitor output") { try self.monitorEngine.start(outputDevice: monitor.id) }
        } else {
            monitorEngine.stopEngine()
        }

        if micPermissionResolved, !micPermissionDenied, let input = selection.input, let blackHole = selection.blackHole {
            mixerEngine.setMicVolume(Float(defaults.object(forKey: "micVolume") as? Double ?? 1.0))
            startWithRetry("Virtual mic") { try self.mixerEngine.start(inputDevice: input.id, outputDevice: blackHole.id) }
        } else {
            mixerEngine.stopEngine()
        }
    }

    private func startWithRetry(_ label: String, _ start: () throws -> Void) {
        do { return try start() } catch {}
        do { try start() }
        catch { showToast("\(label) failed: \(error.localizedDescription) — check Settings (⌘,).") }
    }

    func showToast(_ message: String) {
        toast = message
        toastDismissTask?.cancel()
        toastDismissTask = Task {
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled { toast = nil }
        }
    }

    private func resolveSelection() -> AudioSelection {
        let defaults = UserDefaults.standard
        return DeviceResolver.resolve(
            devices: deviceManager.devices,
            preferredInputUID: defaults.string(forKey: "inputDeviceUID"),
            preferredMonitorUID: defaults.string(forKey: "monitorDeviceUID"),
            defaultInputID: AudioDeviceManager.defaultInputID(),
            defaultOutputID: AudioDeviceManager.defaultOutputID())
    }

    private func requestMicAccess() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: return true
        case .notDetermined: return await AVCaptureDevice.requestAccess(for: .audio)
        default: return false
        }
    }
}
