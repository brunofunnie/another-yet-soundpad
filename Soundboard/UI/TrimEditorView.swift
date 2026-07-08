import AVFoundation
import SwiftUI

struct TrimEditorView: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.dismiss) private var dismiss

    let sound: Sound
    @State private var peaks: [Float] = []
    @State private var duration: TimeInterval = 0
    @State private var trimStart: TimeInterval = 0
    @State private var trimEnd: TimeInterval = 0
    @State private var gain: Float = 1.0
    @State private var loadFailed = false
    @State private var playhead: TimeInterval?
    @State private var playheadTask: Task<Void, Never>?

    var body: some View {
        VStack(spacing: 16) {
            Text("Trim “\(sound.name)”").font(.headline)

            if loadFailed {
                ContentUnavailableView("Can't read audio file", systemImage: "exclamationmark.triangle")
            } else if peaks.isEmpty {
                ProgressView().frame(height: 120)
            } else {
                WaveformView(peaks: peaks, duration: duration,
                             trimStart: $trimStart, trimEnd: $trimEnd,
                             playheadTime: playhead)
                    .frame(height: 120)
                HStack {
                    Text(timeString(trimStart)).monospacedDigit()
                    Spacer()
                    Text("\(timeString(trimEnd - trimStart)) selected").foregroundStyle(.secondary)
                    Spacer()
                    Text(timeString(trimEnd)).monospacedDigit()
                }
                .font(.caption)
                HStack {
                    Text("Volume")
                    Slider(value: $gain, in: 0...2)
                    Text(String(format: "%.0f%%", gain * 100)).monospacedDigit()
                        .frame(width: 44, alignment: .trailing)
                }
            }

            HStack {
                Button("Preview", systemImage: "play.fill") {
                    appState.player.preview(url: appState.store.fileURL(for: sound),
                                            trimStart: trimStart, trimEnd: trimEnd, gain: gain)
                    startPlayheadAnimation()
                }
                .disabled(peaks.isEmpty)
                Button("Stop", systemImage: "stop.fill") {
                    appState.player.stopPreview()
                    stopPlayheadAnimation()
                }
                Spacer()
                Button("Cancel", role: .cancel) { close() }
                Button("Save") { save() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(peaks.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 560)
        .background(.ultraThinMaterial)
        .preferredColorScheme(.dark)
        .task { await load() }
        .onDisappear {
            appState.player.stopPreview()
            stopPlayheadAnimation()
        }
    }

    /// Animates the playhead across the waveform for the duration of the
    /// trimmed preview, ~30fps, purely cosmetic (no gesture / no audio tie-in).
    private func startPlayheadAnimation() {
        playheadTask?.cancel()
        let start = Date()
        let previewStart = trimStart
        let previewDuration = trimEnd - trimStart
        guard previewDuration > 0 else { return }
        playheadTask = Task { @MainActor in
            while !Task.isCancelled {
                let elapsed = Date().timeIntervalSince(start)
                if elapsed >= previewDuration {
                    playhead = nil
                    break
                }
                playhead = previewStart + elapsed
                try? await Task.sleep(for: .seconds(1.0 / 30.0))
            }
        }
    }

    private func stopPlayheadAnimation() {
        playheadTask?.cancel()
        playheadTask = nil
        playhead = nil
    }

    private func load() async {
        let url = appState.store.fileURL(for: sound)
        guard let file = try? AVAudioFile(forReading: url) else {
            loadFailed = true
            return
        }
        duration = Double(file.length) / file.processingFormat.sampleRate
        trimStart = sound.trimStart ?? 0
        trimEnd = sound.trimEnd ?? duration
        gain = sound.gain
        peaks = (try? await WaveformRenderer.peaks(forFileAt: url, bucketCount: 400)) ?? []
        if peaks.isEmpty { loadFailed = true }
    }

    private func save() {
        var updated = sound
        // Store nil for "no trim" so untouched sounds keep playing the whole file.
        updated.trimStart = trimStart > 0.001 ? trimStart : nil
        updated.trimEnd = trimEnd < duration - 0.001 ? trimEnd : nil
        updated.gain = gain
        try? appState.store.update(updated)
        close()
    }

    private func close() {
        appState.player.stopPreview()
        stopPlayheadAnimation()
        dismiss()
    }

    private func timeString(_ t: TimeInterval) -> String {
        String(format: "%d:%05.2f", Int(t) / 60, t.truncatingRemainder(dividingBy: 60))
    }
}
