import SwiftUI

/// Waveform with a highlighted trim region and two draggable edge handles.
/// trimStart/trimEnd are in seconds within 0...duration.
struct WaveformView: View {
    let peaks: [Float]
    let duration: TimeInterval
    @Binding var trimStart: TimeInterval
    @Binding var trimEnd: TimeInterval
    var playheadTime: TimeInterval? = nil

    private let handleWidth: CGFloat = 10

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let startX = duration > 0 ? width * CGFloat(trimStart / duration) : 0
            let endX = duration > 0 ? width * CGFloat(trimEnd / duration) : width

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
                                     with: .color(inRegion ? .accentColor : .secondary.opacity(0.4)))
                    }
                }

                if let playheadTime, duration > 0 {
                    Rectangle()
                        .fill(Color.accentColor)
                        .frame(width: 2)
                        .frame(maxHeight: .infinity)
                        .offset(x: width * CGFloat(playheadTime / duration))
                }

                handle(at: startX)
                    .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .named("waveform")).onChanged { value in
                        let t = Double(value.location.x / width) * duration
                        trimStart = min(max(0, t), trimEnd - 0.01)
                    })
                handle(at: endX)
                    .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .named("waveform")).onChanged { value in
                        let t = Double(value.location.x / width) * duration
                        trimEnd = max(min(duration, t), trimStart + 0.01)
                    })
            }
            .coordinateSpace(name: "waveform")
        }
    }

    private func handle(at x: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 3)
            .fill(Color.accentColor)
            .frame(width: handleWidth)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle().inset(by: -8))
            .offset(x: x - handleWidth / 2)
    }
}
