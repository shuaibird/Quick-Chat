// Test-only app: switches between its own windows. Never touches other apps' windows.
import AppKit

@MainActor
final class FixtureDelegate: NSObject, NSApplicationDelegate {
    var windows: [NSWindow] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard let screen = NSScreen.screens.first else { exit(1) }
        let visible = screen.visibleFrame
        let width = visible.width * 0.45
        let frames = [
            CGRect(x: visible.minX, y: visible.minY + 40, width: width, height: visible.height - 80),
            CGRect(x: visible.maxX - width, y: visible.minY + 40, width: width, height: visible.height - 80),
        ] + NSScreen.screens.dropFirst().prefix(1).map { $0.visibleFrame.insetBy(dx: 40, dy: 40) }
        windows = frames.enumerated().map { index, frame in
            let window = NSWindow(contentRect: frame, styleMask: [.titled], backing: .buffered, defer: false)
            window.title = "Quick Chat Positioning Test \(index + 1)"
            let label = NSTextField(labelWithString: "Temporary test window — closes automatically")
            label.frame = CGRect(x: 24, y: 40, width: 400, height: 24)
            window.contentView?.addSubview(label)
            window.orderFront(nil)
            window.setFrameOrigin(frame.origin)
            return window
        }
        for (delay, index) in [(0.3, 0), (1.7, 1), (3.1, min(2, windows.count - 1))] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [self] in
                NSApp.activate()
                windows[index].makeKeyAndOrderFront(nil)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { NSApp.terminate(nil) }
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = FixtureDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.regular)
    withExtendedLifetime(delegate) { app.run() }
}
