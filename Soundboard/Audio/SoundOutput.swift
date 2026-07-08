import Foundation

@MainActor
protocol SoundOutput: AnyObject {
    var canPlay: Bool { get }
    /// Opens its own AVAudioFile from `url` — files must not be shared across outputs.
    func play(fileAt url: URL, segment: PlaybackSegment, gain: Float, id: UUID,
              onFinished: @escaping @MainActor () -> Void)
    func stop(id: UUID)
    func stopAll()
}
