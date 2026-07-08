import AVFoundation

/// One AVAudioPlayerNode per sound id, attached lazily to an engine's mixer.
/// Retriggering an id restarts playback; distinct ids overlap.
@MainActor
final class SoundPlayerBank {
    private unowned let engine: AVAudioEngine
    private unowned let mixer: AVAudioMixerNode
    private var nodes: [UUID: AVAudioPlayerNode] = [:]
    // node.stop() fires the completion of the schedule it interrupts; the
    // generation counter lets us ignore those stale callbacks on retrigger.
    private var generations: [UUID: Int] = [:]
    // The format each node is currently connected with, so we can detect a
    // channel-count/format change on retrigger and reconnect instead of
    // crashing (AVFoundation raises on a channel-count mismatch).
    private var formats: [UUID: AVAudioFormat] = [:]

    init(engine: AVAudioEngine, mixer: AVAudioMixerNode) {
        self.engine = engine
        self.mixer = mixer
    }

    func play(fileAt url: URL, segment: PlaybackSegment, gain: Float, id: UUID,
              onFinished: @escaping @MainActor () -> Void) {
        guard engine.isRunning, let file = try? AVAudioFile(forReading: url) else {
            onFinished()
            return
        }
        let node: AVAudioPlayerNode
        if let existing = nodes[id] {
            node = existing
            if formats[id] != file.processingFormat {
                node.stop()
                engine.disconnectNodeOutput(node)
                engine.connect(node, to: mixer, format: file.processingFormat)
                formats[id] = file.processingFormat
            }
        } else {
            node = AVAudioPlayerNode()
            engine.attach(node)
            engine.connect(node, to: mixer, format: file.processingFormat)
            nodes[id] = node
            formats[id] = file.processingFormat
        }
        node.stop()
        let generation = (generations[id] ?? 0) + 1
        generations[id] = generation
        node.volume = gain
        node.scheduleSegment(
            file, startingFrame: segment.start, frameCount: segment.count, at: nil,
            completionCallbackType: .dataPlayedBack
        ) { [weak self] _ in
            Task { @MainActor in
                guard self?.generations[id] == generation else { return }
                onFinished()
            }
        }
        node.play()
    }

    func stop(id: UUID) {
        generations[id, default: 0] += 1
        nodes[id]?.stop()
    }

    func stopAll() {
        for id in nodes.keys { stop(id: id) }
    }

    func removeNode(id: UUID) {
        stop(id: id)
        if let node = nodes.removeValue(forKey: id) {
            engine.detach(node)
        }
        formats.removeValue(forKey: id)
    }
}
