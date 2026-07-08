import SwiftUI

enum Theme {
    static let accent = Color(red: 1.00, green: 0.37, blue: 0.12)     // #FF5F1F
    static let accentDeep = Color(red: 1.00, green: 0.18, blue: 0.33) // #FF2D55
    static var emberGradient: LinearGradient {
        LinearGradient(colors: [accent, accentDeep],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }
    static let tileFill = Color.white.opacity(0.06)
    static let tileBorder = Color.white.opacity(0.10)
    static let cornerRadius: CGFloat = 14
}

/// Behind-window blur that gives the app its glass body.
struct VisualEffectBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.blendingMode = .behindWindow
        view.material = .underWindowBackground
        view.state = .active
        return view
    }
    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

/// Makes the hosting window non-opaque so the blur actually shows the desktop.
struct WindowAccessor: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            guard let window = view.window else { return }
            window.isOpaque = false
            window.backgroundColor = .clear
            window.titlebarAppearsTransparent = true
        }
        return view
    }
    func updateNSView(_ nsView: NSView, context: Context) {}
}
