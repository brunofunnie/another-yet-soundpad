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
    /// Flips true to (re)present the onboarding sheet on demand — set by
    /// Settings' "Show Onboarding" replay button; ContentView observes it
    /// and resets it back to false once the sheet is dismissed.
    @Published var showOnboarding = false
    /// Registered by SoundGridView (which owns every trim/hotkey/rename/
    /// new-group presentation target): closes all of them. ContentView calls
    /// this BEFORE presenting the onboarding sheet — Settings lives in a
    /// separate window, so its "Show Onboarding" button can fire while a
    /// sheet or alert is already up on the main window, and macOS won't
    /// stack a second sheet on top of it.
    var dismissActivePresentations: (() -> Void)?
    @Published private(set) var selection = AudioSelection()
    @Published private(set) var libraryFolderMissing = false

    private var cancellables: Set<AnyCancellable> = []
    private var toastDismissTask: Task<Void, Never>?
    private var micPermissionResolved = false
    /// True only for production instances (no `storeRoot` injected). Gates
    /// every write to `libraryFolderPath` in real UserDefaults so
    /// storeRoot-injected test instances stay fully hermetic even when they
    /// call `setLibraryFolder`/`createMissingLibraryFolder` — those must
    /// never leak a temp-dir path into the developer's real defaults.
    private let persistsLibraryFolderPath: Bool

    /// `storeRoot` is a test-only injection point: when provided, catalog
    /// metadata lands directly in it and its library folder lives in a
    /// `Library` subdirectory (both inside the caller's temp dir, so tests
    /// stay hermetic) — the persisted `libraryFolderPath` default is bypassed
    /// entirely so tests never touch real UserDefaults. Production resolves
    /// (and, on first run, persists) the library folder from that default.
    init(storeRoot: URL? = nil) {
        let catalogDirectory = storeRoot ?? SoundStore.defaultCatalogDirectory()
        let libraryFolder = storeRoot?.appendingPathComponent("Library", isDirectory: true)
            ?? Self.resolvePersistedLibraryFolder()
        persistsLibraryFolderPath = storeRoot == nil
        do {
            store = try SoundStore(catalogDirectory: catalogDirectory, libraryFolder: libraryFolder)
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
        // Entries dropped by a legacy-catalog migration (missing files) left
        // per-id key combos behind in UserDefaults — clear them so those
        // hotkeys don't stay claimed by sounds that no longer exist.
        hotkeyCenter.cleanupBindings(for: store.migrationDroppedSoundIDs)

        // Launch scan: picks up files added/removed on disk (Finder, sync,
        // another machine) since the last run. Runs AFTER registerAll() so
        // any sound discovered here fires onImport -> HotkeyCenter.register —
        // that hook is wired in HotkeyCenter's init above (before
        // registerAll() even runs), so it's already live by the time this
        // scan fires; the ordering just determines whether registerAll()'s
        // initial sweep sees these sounds or the scan's onImport callback
        // registers them individually right after.
        // A missing library folder makes scan() throw (.libraryFolderMissing
        // — deliberately, so it can't prune the whole catalog); `try?`
        // tolerates it and the refresh on the next line raises the banner.
        try? store.scan()
        refreshLibraryFolderMissing()

        // Engines stop themselves on a coreaudiod restart / device
        // reconfiguration; restartAudio() is idempotent and rebinds devices.
        mixerEngine.onConfigurationChange = { [weak self] in self?.restartAudio() }
        monitorEngine.onConfigurationChange = { [weak self] in self?.restartAudio() }
    }

    private static func resolvePersistedLibraryFolder() -> URL {
        let defaults = UserDefaults.standard
        if let saved = defaults.string(forKey: "libraryFolderPath"), !saved.isEmpty {
            return URL(fileURLWithPath: saved, isDirectory: true)
        }
        let resolved = SoundStore.defaultLibraryFolder()
        // First run: create the default folder too (SoundStore.init no
        // longer creates it) — a fresh install must never greet the user
        // with the missing-folder banner. A USER-configured path that later
        // vanishes (external drive, Finder delete) is exactly the case the
        // banner exists for, and that path takes the early return above.
        try? FileManager.default.createDirectory(at: resolved, withIntermediateDirectories: true)
        defaults.set(resolved.path, forKey: "libraryFolderPath")
        return resolved
    }

    /// Rescans the library folder for on-disk changes (Finder-side adds or
    /// removals) and surfaces the result as a toast. Also used by the
    /// "Rescan" Settings button. A missing folder gets its own toast (and
    /// the banner, via the flag refresh) — scan() throws in that case rather
    /// than pruning, so an unmounted drive never wipes the catalog.
    func rescanLibrary() {
        do {
            let result = try store.scan()
            showToast("Rescan: \(result.added) added, \(result.pruned) removed")
        } catch SoundStoreError.libraryFolderMissing {
            showToast("Library folder missing")
        } catch {
            showToast("Rescan: 0 added, 0 removed")
        }
        refreshLibraryFolderMissing()
    }

    /// Re-points the library folder (Settings "Choose…"), persists the new
    /// path, and refreshes the missing-folder banner state. Choosing the
    /// already-current folder skips the confirmation toast (nothing changed
    /// — this also covers the banner's Create button, where the banner
    /// disappearing is the feedback).
    func setLibraryFolder(_ url: URL) {
        let changed = url.standardizedFileURL.path != store.libraryFolder.standardizedFileURL.path
        store.setLibraryFolder(url)
        if persistsLibraryFolderPath {
            UserDefaults.standard.set(url.path, forKey: "libraryFolderPath")
        }
        refreshLibraryFolderMissing()
        if changed { showToast("Library folder set to \(url.lastPathComponent)") }
    }

    /// StatusBanner's "Create" action: re-creates the currently configured
    /// (but missing) folder in place and rescans it.
    func createMissingLibraryFolder() {
        setLibraryFolder(store.libraryFolder)
    }

    private func refreshLibraryFolderMissing() {
        var isDirectory: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: store.libraryFolder.path, isDirectory: &isDirectory)
        libraryFolderMissing = !exists || !isDirectory.boolValue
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
        Log.audio.info("restartAudio: input=\(self.describe(self.selection.input), privacy: .public) monitor=\(self.describe(self.selection.monitorOutput), privacy: .public) virtualMic=\(self.describe(self.selection.virtualMic), privacy: .public) micPermissionResolved=\(self.micPermissionResolved, privacy: .public) micPermissionDenied=\(self.micPermissionDenied, privacy: .public)")
        let defaults = UserDefaults.standard

        if let monitor = selection.monitorOutput {
            monitorEngine.setVolume(Float(defaults.object(forKey: "monitorVolume") as? Double ?? 1.0))
            monitorEngine.isMuted = defaults.bool(forKey: "monitorMuted")
            startWithRetry("Monitor output") { try self.monitorEngine.start(outputDevice: monitor.id) }
        } else {
            monitorEngine.stopEngine()
        }

        if micPermissionResolved, !micPermissionDenied, let input = selection.input, let virtualMic = selection.virtualMic {
            mixerEngine.setMicVolume(Float(defaults.object(forKey: "micVolume") as? Double ?? 1.0))
            startWithRetry("Virtual mic") { try self.mixerEngine.start(input: input, virtualMic: virtualMic) }
        } else {
            mixerEngine.stopEngine()
        }
    }

    private func startWithRetry(_ label: String, _ start: () throws -> Void) {
        do {
            try start()
            return
        } catch {
            Log.audio.error("\(label, privacy: .public) failed on first attempt: \(error.localizedDescription, privacy: .public)")
        }
        do {
            try start()
            Log.audio.info("\(label, privacy: .public) succeeded on retry")
        }
        catch { showToast("\(label) failed: \(error.localizedDescription) — check Settings (⌘,).") }
    }

    private func describe(_ device: AudioDevice?) -> String {
        guard let device else { return "none" }
        return "\(device.name)(\(device.id))"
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
            preferredVirtualMicUID: defaults.string(forKey: "virtualMicUID"),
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
