import AVFoundation

/// Engine A: selected physical mic -> micGain -> main mixer -> BlackHole.
/// Sound players attach to the same main mixer, so other apps listening to
/// BlackHole hear voice + sounds together.
@MainActor
final class MixerEngine: ObservableObject, SoundOutput {
    private let engine = AVAudioEngine()
    private let micGain = AVAudioMixerNode()
    private lazy var bank = SoundPlayerBank(engine: engine, mixer: engine.mainMixerNode)
    @Published private(set) var isRunning = false
    private var micVolume: Float = 1.0
    private var configObserver: NSObjectProtocol?
    private var lastMicLevelLogDate = Date.distantPast
    private var aggregateID: AudioDeviceID?

    /// Fires when AVAudioEngine posts a configuration-change notification
    /// (coreaudiod restart, device reconfiguration, ...) — the engine has
    /// already stopped itself at that point, so callers should restart it.
    var onConfigurationChange: (() -> Void)?

    /// Test seam: lets tests post the real engine's configuration-change
    /// notification without exposing the AVAudioEngine itself.
    var configurationChangeNotificationObject: AnyObject { engine }

    init() {
        engine.attach(micGain)
        configObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                Log.audio.info("MixerEngine: configuration change notification received, engine.isRunning=\(self.engine.isRunning, privacy: .public)")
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

    /// Binds engine input AND output to a single private aggregate device
    /// fusing `input` (mic) and `virtualMic`. AVAudioEngine on macOS delivers
    /// zero IO cycles when inputNode and outputNode are bound to two
    /// different physical devices, so both sides must share one device.
    func start(input: AudioDevice, virtualMic: AudioDevice) throws {
        engine.stop()
        micGain.removeTap(onBus: 0)
        if let aggregateID {
            AggregateDevice.destroy(aggregateID)
            self.aggregateID = nil
        }
        guard let newAggregateID = AggregateDevice.create(micUID: input.uid, blackHoleUID: virtualMic.uid) else {
            throw AudioEngineError.aggregateCreationFailed
        }
        aggregateID = newAggregateID
        // Bind devices before reading formats — the input format depends on the device.
        try engine.inputNode.bind(to: newAggregateID)
        try engine.outputNode.bind(to: newAggregateID)
        let micFormat = engine.inputNode.inputFormat(forBus: 0)
        // connect() replaces any existing connection, so restarts are safe.
        engine.connect(engine.inputNode, to: micGain, format: micFormat)
        engine.connect(micGain, to: engine.mainMixerNode, format: micFormat)
        micGain.outputVolume = micVolume
        // Explicit connect: the implicit mixer -> output auto-connection
        // freezes its format at first touch and can go stale after a
        // device rebind, so (re)connect explicitly with format: nil.
        engine.connect(engine.mainMixerNode, to: engine.outputNode, format: nil)
        engine.prepare()
        try engine.start()
        isRunning = true
        Log.audio.info("MixerEngine started: aggregateID=\(newAggregateID, privacy: .public) inputDevice=\(input.id, privacy: .public) outputDevice=\(virtualMic.id, privacy: .public) sampleRate=\(micFormat.sampleRate, privacy: .public) channels=\(micFormat.channelCount, privacy: .public) micGain=\(self.micGain.outputVolume, privacy: .public)")
        installMicLevelTap()
    }

    func stopEngine() {
        micGain.removeTap(onBus: 0)
        engine.stop()
        isRunning = false
        if let aggregateID {
            AggregateDevice.destroy(aggregateID)
            self.aggregateID = nil
        }
        Log.audio.info("MixerEngine stopped")
    }

    func setMicVolume(_ value: Float) {
        micVolume = value
        micGain.outputVolume = value
    }

    // MARK: - Mic level diagnostics

    /// Installs a diagnostic tap that logs the mic's peak amplitude at most
    /// once every 2 seconds. This is the key signal for whether mic audio is
    /// entering the engine at all (bug: "mic apparently not reaching BlackHole").
    private func installMicLevelTap() {
        micGain.removeTap(onBus: 0) // guard against double-install
        lastMicLevelLogDate = .distantPast
        micGain.installTap(onBus: 0, bufferSize: 4_096, format: nil) { [weak self] buffer, _ in
            let level = MixerEngine.maxAbsAmplitude(of: buffer)
            Task { @MainActor [weak self] in
                self?.logMicLevelIfDue(level)
            }
        }
    }

    private func logMicLevelIfDue(_ level: Float) {
        let now = Date()
        guard now.timeIntervalSince(lastMicLevelLogDate) >= 2 else { return }
        lastMicLevelLogDate = now
        Log.audio.info("mic level: \(level, privacy: .public)")
    }

    private static func maxAbsAmplitude(of buffer: AVAudioPCMBuffer) -> Float {
        guard let channelData = buffer.floatChannelData else { return 0 }
        let frameLength = Int(buffer.frameLength)
        var peak: Float = 0
        for channel in 0..<Int(buffer.format.channelCount) {
            let samples = channelData[channel]
            for frame in 0..<frameLength {
                peak = max(peak, abs(samples[frame]))
            }
        }
        return peak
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
