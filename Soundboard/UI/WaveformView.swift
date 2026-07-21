import SwiftUI

/// Waveform with a highlighted trim region and two draggable edge handles.
/// trimStart/trimEnd are in seconds within 0...duration. When `visibleRange`
/// is set, the peaks and the x-axis cover only that window (zoomed view).
struct WaveformView: View {
    let peaks: [Float]
    let duration: TimeInterval
    @Binding var trimStart: TimeInterval
    @Binding var trimEnd: TimeInterval
    var playheadTime: TimeInterval? = nil
    var visibleRange: ClosedRange<TimeInterval>? = nil
    /// Fired when a handle drag ends — the trim editor uses it to decide
    /// on auto-zoom (never mid-drag, so the mapping stays stable).
    var onDragEnded: (() -> Void)? = nil

    private let handleWidth: CGFloat = 10

    private var range: ClosedRange<TimeInterval> {
        visibleRange ?? 0...max(duration, 0.001)
    }

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let lower = range.lowerBound
            let span = range.upperBound - range.lowerBound
            let startX = span > 0 ? width * CGFloat((trimStart - lower) / span) : 0
            let endX = span > 0 ? width * CGFloat((trimEnd - lower) / span) : width

            ZStack(alignment: .leading) {
                Canvas { context, size in
                    guard !peaks.isEmpty else { return }
                    let barWidth = size.width / CGFloat(peaks.count)
                    for (index, peak) in peaks.enumerated() {
                        let x = CGFloat(index) * barWidth
                        let inRegion = x >= startX && x <= endX
                        let barHeight = max(1, CGFloat(peak) * size.height)
                        let rect = CGRect(x: x, y: (size.height - barHeight) / 2,
                                          width: max(0.5, barWidth * 0.8), height: barHeight)
                        context.fill(Path(rect),
                                     with: .color(inRegion ? Theme.accent : .secondary.opacity(0.4)))
                    }
                }

                if let playheadTime, span > 0, range.contains(playheadTime) {
                    Rectangle()
                        .fill(Theme.accentDeep)
                        .frame(width: 2)
                        .frame(maxHeight: .infinity)
                        .offset(x: width * CGFloat((playheadTime - lower) / span))
                }

                handle(at: startX)
                    .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .named("waveform"))
                        .onChanged { value in
                            let t = lower + Double(value.location.x / width) * span
                            trimStart = min(max(lower, t), trimEnd - 0.01)
                        }
                        .onEnded { _ in onDragEnded?() })
                handle(at: endX)
                    .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .named("waveform"))
                        .onChanged { value in
                            let t = lower + Double(value.location.x / width) * span
                            trimEnd = max(min(range.upperBound, t), trimStart + 0.01)
                        }
                        .onEnded { _ in onDragEnded?() })
            }
            .coordinateSpace(name: "waveform")
        }
    }

    private func handle(at x: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 3)
            .fill(Theme.accent)
            .frame(width: handleWidth)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle().inset(by: -8))
            .offset(x: x - handleWidth / 2)
    }
}
