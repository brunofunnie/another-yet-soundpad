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

    init() {
        engine.attach(micGain)
    }

    func start(inputDevice: AudioDeviceID, outputDevice: AudioDeviceID) throws {
        engine.stop()
        // Bind devices before reading formats — the input format depends on the device.
        try engine.inputNode.bind(to: inputDevice)
        try engine.outputNode.bind(to: outputDevice)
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
    }

    func stopEngine() {
        engine.stop()
        isRunning = false
    }

    func setMicVolume(_ value: Float) {
        micVolume = value
        micGain.outputVolume = value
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
