import XCTest
import AVFoundation
@testable import Soundboard

@MainActor
final class SpyOutput: SoundOutput {
    var canPlay = true
    var played: [(url: URL, segment: PlaybackSegment, gain: Float, id: UUID)] = []
    var finishHandlers: [UUID: @MainActor () -> Void] = [:]
    var stopped: [UUID] = []
    var stopAllCount = 0

    func play(fileAt url: URL, segment: PlaybackSegment, gain: Float, id: UUID,
              onFinished: @escaping @MainActor () -> Void) {
        played.append((url, segment, gain, id))
        finishHandlers[id] = onFinished
    }
    func stop(id: UUID) { stopped.append(id) }
    func stopAll() { stopAllCount += 1 }
}

@MainActor
final class SoundPlayerTests: XCTestCase {
    var store: SoundStore!
    var mixer: SpyOutput!
    var monitor: SpyOutput!
    var player: SoundPlayer!
    var sound: Sound!

    override func setUp() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("SoundPlayerTests-\(UUID().uuidString)", isDirectory: true)
        let libraryFolder = root.appendingPathComponent("Library", isDirectory: true)
        // SoundStore.init no longer creates the library folder (a vanished
        // folder must stay detectably missing) — tests create it up front.
        try FileManager.default.createDirectory(at: libraryFolder, withIntermediateDirectories: true)
        store = try SoundStore(catalogDirectory: root.appendingPathComponent("Catalog", isDirectory: true),
                                libraryFolder: libraryFolder)
        let wav = FileManager.default.temporaryDirectory
            .appendingPathComponent("sp-\(UUID().uuidString).wav")
        try TestAudioFile.makeSineWAV(at: wav, duration: 1.0) // 44100 frames
        sound = try store.importSound(from: wav, toGroup: nil)
        mixer = SpyOutput()
        monitor = SpyOutput()
        player = SoundPlayer(mixerOutput: mixer, monitorOutput: monitor, store: store)
        addTeardownBlock { [root, wav] in
            try? FileManager.default.removeItem(at: root)
            try? FileManager.default.removeItem(at: wav)
        }
    }

    func testTriggerSchedulesOnBothOutputsWithTrimApplied() throws {
        var trimmed = sound!
        trimmed.trimStart = 0.25
        trimmed.trimEnd = 0.75
        try store.update(trimmed)
        player.trigger(trimmed)
        XCTAssertEqual(mixer.played.count, 1)
        XCTAssertEqual(monitor.played.count, 1)
        XCTAssertEqual(mixer.played[0].segment.start, 11_025)
        XCTAssertEqual(mixer.played[0].segment.count, 22_050)
        XCTAssertTrue(player.playingIDs.contains(sound.id))
    }

    func testFinishClearsPlayingState() {
        player.trigger(sound)
        monitor.finishHandlers[sound.id]?()
        XCTAssertFalse(player.playingIDs.contains(sound.id))
    }

    func testStopStopsBothOutputs() {
        player.trigger(sound)
        player.stop(sound)
        XCTAssertEqual(mixer.stopped, [sound.id])
        XCTAssertEqual(monitor.stopped, [sound.id])
        XCTAssertFalse(player.playingIDs.contains(sound.id))
    }

    func testStopAll() {
        player.trigger(sound)
        player.stopAll()
        XCTAssertEqual(mixer.stopAllCount, 1)
        XCTAssertEqual(monitor.stopAllCount, 1)
        XCTAssertTrue(player.playingIDs.isEmpty)
    }

    func testMissingFileReportsError() throws {
        var errors: [String] = []
        player.onError = { errors.append($0) }
        var ghost = sound!
        ghost.relativePath = "deleted.wav"
        player.trigger(ghost)
        XCTAssertEqual(errors.count, 1)
        XCTAssertTrue(mixer.played.isEmpty)
    }

    func testPreviewGoesToMonitorOnly() {
        player.preview(url: store.fileURL(for: sound), trimStart: 0, trimEnd: 0.5, gain: 1.0)
        XCTAssertEqual(monitor.played.count, 1)
        XCTAssertTrue(mixer.played.isEmpty)
    }

    func testRetriggerSchedulesOnBothOutputsAgain() {
        player.trigger(sound)
        player.trigger(sound)
        XCTAssertEqual(mixer.played.count, 2)
        XCTAssertEqual(monitor.played.count, 2)
        XCTAssertEqual(mixer.played[1].id, sound.id)
        XCTAssertTrue(player.playingIDs.contains(sound.id))
    }

    func testFallbackClearsPlayingStateWhenCompletionNeverArrives() async throws {
        // SpyOutput never calls onFinished — simulates .dataPlayedBack not
        // firing, which is the reported "tile playing state never clears" bug.
        var trimmed = sound!
        trimmed.trimStart = 0
        trimmed.trimEnd = 0.2
        try store.update(trimmed)
        player.trigger(trimmed)
        XCTAssertTrue(player.playingIDs.contains(sound.id))
        try await Task.sleep(for: .seconds(1.5))
        XCTAssertFalse(player.playingIDs.contains(sound.id))
    }

    func testInvalidTrimReportsTrimError() throws {
        var errors: [String] = []
        player.onError = { errors.append($0) }
        var degenerate = sound!
        degenerate.trimStart = 0.5
        degenerate.trimEnd = 0.5
        try store.update(degenerate)
        player.trigger(degenerate)
        XCTAssertEqual(errors.count, 1)
        XCTAssertTrue(errors[0].contains("trim range is invalid"))
        XCTAssertTrue(mixer.played.isEmpty)
        XCTAssertFalse(player.playingIDs.contains(sound.id))
    }

    func testTilePreviewPlaysMonitorOnlyWithTrimAndSetsState() throws {
        var trimmed = sound!
        trimmed.trimStart = 0.25
        trimmed.trimEnd = 0.75
        try store.update(trimmed)
        player.preview(trimmed)
        XCTAssertEqual(mixer.played.count, 0)
        XCTAssertEqual(monitor.played.count, 1)
        XCTAssertEqual(monitor.played[0].segment.start, 11_025)
        XCTAssertEqual(monitor.played[0].segment.count, 22_050)
        XCTAssertEqual(player.previewingSoundID, sound.id)
        XCTAssertTrue(player.playingIDs.isEmpty)
    }

    func testPreviewFinishClearsPreviewState() {
        player.preview(sound)
        monitor.finishHandlers[monitor.played[0].id]?()
        XCTAssertNil(player.previewingSoundID)
    }

    func testStopPreviewStopsMonitorAndClearsState() {
        player.preview(sound)
        let previewID = monitor.played[0].id
        player.stopPreview()
        XCTAssertEqual(monitor.stopped, [previewID])
        XCTAssertNil(player.previewingSoundID)
    }

    func testPreviewMissingFileReportsErrorWithoutState() throws {
        var errors: [String] = []
        player.onError = { errors.append($0) }
        var ghost = sound!
        ghost.relativePath = "missing-\(UUID().uuidString).wav"
        player.preview(ghost)
        XCTAssertEqual(errors.count, 1)
        XCTAssertNil(player.previewingSoundID)
        XCTAssertTrue(monitor.played.isEmpty)
    }

    func testTrimEditorPreviewClearsTilePreviewState() {
        player.preview(sound)
        XCTAssertNotNil(player.previewingSoundID)
        player.preview(url: store.fileURL(for: sound), trimStart: nil, trimEnd: nil, gain: 1)
        XCTAssertNil(player.previewingSoundID)
    }
}
