import AVFoundation

/// Engine B: sound players -> user's own output device (headphones/speakers).
@MainActor
final class MonitorEngine: ObservableObject, SoundOutput {
    private let engine = AVAudioEngine()
    private lazy var bank = SoundPlayerBank(engine: engine, mixer: engine.mainMixerNode)
    @Published private(set) var isRunning = false

    var isMuted: Bool = false {
        didSet { engine.mainMixerNode.outputVolume = isMuted ? 0 : storedVolume }
    }

    private var storedVolume: Float = 1.0

    /// Internal accessor for tests: the effective volume on the main mixer.
    var currentOutputVolume: Float { engine.mainMixerNode.outputVolume }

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
    }

    func stopEngine() {
        engine.stop()
        isRunning = false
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
