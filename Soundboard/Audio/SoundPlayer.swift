import AVFoundation

/// Facade: triggers sounds on both engines, tracks playing state for the UI.
@MainActor
final class SoundPlayer: ObservableObject {
    @Published private(set) var playingIDs: Set<UUID> = []
    var onError: ((String) -> Void)?

    private let mixerOutput: SoundOutput
    private let monitorOutput: SoundOutput
    private let store: SoundStore
    private let previewID = UUID()

    init(mixerOutput: SoundOutput, monitorOutput: SoundOutput, store: SoundStore) {
        self.mixerOutput = mixerOutput
        self.monitorOutput = monitorOutput
        self.store = store
    }

    func trigger(_ sound: Sound) {
        let url = store.fileURL(for: sound)
        guard let file = try? AVAudioFile(forReading: url) else {
            onError?("Can't play \"\(sound.name)\" — file missing or unreadable.")
            return
        }
        guard let segment = TrimMath.frameRange(
            trimStart: sound.trimStart, trimEnd: sound.trimEnd,
            sampleRate: file.processingFormat.sampleRate, fileLength: file.length)
        else {
            onError?("Can't play \"\(sound.name)\" — trim range is invalid.")
            return
        }
        playingIDs.insert(sound.id)
        // Both outputs end at the same time; the monitor callback clears state.
        // (When the mixer engine is down, e.g. BlackHole missing, monitor still fires.)
        mixerOutput.play(fileAt: url, segment: segment, gain: sound.gain, id: sound.id, onFinished: {})
        monitorOutput.play(fileAt: url, segment: segment, gain: sound.gain, id: sound.id) { [weak self] in
            self?.playingIDs.remove(sound.id)
        }
    }

    func stop(_ sound: Sound) {
        mixerOutput.stop(id: sound.id)
        monitorOutput.stop(id: sound.id)
        playingIDs.remove(sound.id)
    }

    func stopAll() {
        mixerOutput.stopAll()
        monitorOutput.stopAll()
        playingIDs.removeAll()
    }

    /// Trim-editor preview: plays a candidate range on the monitor only,
    /// so the people in your call don't hear you editing.
    func preview(url: URL, trimStart: TimeInterval?, trimEnd: TimeInterval?, gain: Float) {
        guard let file = try? AVAudioFile(forReading: url),
              let segment = TrimMath.frameRange(
                  trimStart: trimStart, trimEnd: trimEnd,
                  sampleRate: file.processingFormat.sampleRate, fileLength: file.length)
        else { return }
        monitorOutput.play(fileAt: url, segment: segment, gain: gain, id: previewID, onFinished: {})
    }

    func stopPreview() {
        monitorOutput.stop(id: previewID)
    }
}
