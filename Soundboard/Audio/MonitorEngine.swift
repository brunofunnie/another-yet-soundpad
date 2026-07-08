import AVFoundation

/// Engine B: sound players -> user's own output device (headphones/speakers).
@MainActor
final class MonitorEngine: ObservableObject, SoundOutput {
    private let engine = AVAudioEngine()
    private lazy var bank = SoundPlayerBank(engine: engine, mixer: engine.mainMixerNode)
    @Published private(set) var isRunning = false
    private var configObserver: NSObjectProtocol?

    /// Fires when AVAudioEngine posts a configuration-change notification
    /// (coreaudiod restart, device reconfiguration, ...) — the engine has
    /// already stopped itself at that point, so callers should restart it.
    var onConfigurationChange: (() -> Void)?

    /// Test seam: lets tests post the real engine's configuration-change
    /// notification without exposing the AVAudioEngine itself.
    var configurationChangeNotificationObject: AnyObject { engine }

    var isMuted: Bool = false {
        didSet { engine.mainMixerNode.outputVolume = isMuted ? 0 : storedVolume }
    }

    private var storedVolume: Float = 1.0

    /// Internal accessor for tests: the effective volume on the main mixer.
    var currentOutputVolume: Float { engine.mainMixerNode.outputVolume }

    init() {
        configObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                Log.audio.info("MonitorEngine: configuration change notification received, engine.isRunning=\(self.engine.isRunning, privacy: .public)")
                // AVAudioEngine also posts this notification as a side effect of
                // our own device rebinds (see start()), not just spontaneous
                // failures — so only treat it as a real crash (and restart) if
                // the engine has actually stopped, per Apple's documented
                // guidance for this notification.
                guard !self.engine.isRunning else { return }
                self.isRunning = false
                self.onConfigurationChange?()
            }
        }
    }

    deinit {
        if let configObserver {
            NotificationCenter.default.removeObserver(configObserver)
        }
    }

    func setVolume(_ value: Float) {
        storedVolume = value
        engine.mainMixerNode.outputVolume = isMuted ? 0 : value
    }

    func start(outputDevice: AudioDeviceID) throws {
        engine.stop()
        try engine.outputNode.bind(to: outputDevice)
        engine.mainMixerNode.outputVolume = isMuted ? 0 : storedVolume
        // Explicit connect: the implicit mixer -> output auto-connection
        // freezes its format at first touch and can go stale after a
        // device rebind, so (re)connect explicitly with format: nil.
        engine.connect(engine.mainMixerNode, to: engine.outputNode, format: nil)
        engine.prepare()
        try engine.start()
        isRunning = true
        Log.audio.info("MonitorEngine started: outputDevice=\(outputDevice, privacy: .public) isRunning=\(self.isRunning, privacy: .public)")
    }

    func stopEngine() {
        engine.stop()
        isRunning = false
        Log.audio.info("MonitorEngine stopped: isRunning=\(self.isRunning, privacy: .public)")
    }

    // MARK: - SoundOutput

    var canPlay: Bool { engine.isRunning }

    func play(fileAt url: URL, segment: PlaybackSegment, gain: Float, id: UUID,
              onFinished: @escaping @MainActor () -> Void) {
        bank.play(fileAt: url, segment: segment, gain: gain, id: id, onFinished: onFinished)
    }

    func stop(id: UUID) { bank.stop(id: id) }
    func stopAll() { bank.stopAll() }
}
