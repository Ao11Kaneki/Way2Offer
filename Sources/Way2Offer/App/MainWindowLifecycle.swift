import SwiftUI
import AppKit

enum MainWindowScene {
    static let id = "way2offer-main-v2"
}

private struct MainWindowRegistrar: NSViewRepresentable {
    let onWindow: (NSWindow) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            if let window = view.window { onWindow(window) }
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async {
            if let window = nsView.window { onWindow(window) }
        }
    }
}

/// Capture the scene's openWindow action and NSWindow while alive so closing
/// hides the window in background while preserving exact UI state.
struct MainWindowLifecycle: ViewModifier {
    @Environment(\.openWindow) private var openWindow
    let delegate: AppDelegate

    func body(content: Content) -> some View {
        content
            .background(WindowTitlebarDoubleClick().frame(width: 0, height: 0))
            .background(MainWindowRegistrar { window in
                delegate.registerMainWindow(window)
            }.frame(width: 0, height: 0))
            .onAppear {
                delegate.reopenMainWindow = { openWindow(id: MainWindowScene.id) }
            }
    }
}
