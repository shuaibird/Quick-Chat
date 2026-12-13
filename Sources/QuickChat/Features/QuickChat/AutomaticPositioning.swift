import AppKit

/// Core Graphics includes browser autocomplete popups among layer-zero windows.
/// Resolve short overlays near the top of a larger same-app window to their parent.
/// Bounds here use Quartz coordinates (origin at the top-left of the main display).
enum PositioningWindowSelection {
    struct Window: Equatable {
        let id: CGWindowID
        let bounds: CGRect
    }

    static func frontmost(in windows: [Window]) -> Window? {
        let usable = windows.filter { $0.bounds.width >= 80 && $0.bounds.height >= 80 }
        guard var selected = usable.first else { return nil }
        for parent in usable.dropFirst() {
            let overlay = selected.bounds
            let frame = parent.bounds
            guard overlay.width >= overlay.height * 2,
                  overlay.height <= frame.height / 2,
                  overlay.minY - frame.minY >= -8,
                  overlay.minY - frame.minY <= 120,
                  frame.insetBy(dx: -8, dy: -8).contains(overlay) else { continue }
            selected = parent
        }
        return selected
    }
}

/// Geometry only: no window titles, contents, Accessibility, or screen capture.
enum OppositeSidePlacement {
    static func appKitFrame(_ quartzFrame: CGRect, primaryTop: CGFloat) -> CGRect {
        CGRect(x: quartzFrame.minX, y: primaryTop - quartzFrame.maxY,
               width: quartzFrame.width, height: quartzFrame.height)
    }

    static func screenIndex(for frame: CGRect, screens: [CGRect]) -> Int? {
        let areas = screens.map { screen -> CGFloat in
            let overlap = screen.intersection(frame)
            return overlap.isNull ? 0 : overlap.width * overlap.height
        }
        // Prefer the first display on ties, including mirrored displays with identical frames.
        guard let index = areas.indices.max(by: { a, b in
            areas[a] == areas[b] ? a > b : areas[a] < areas[b]
        }), areas[index] > 0 else { return nil }
        return index
    }

    static func origin(panel: CGRect, activeWindow: CGRect, screens: [CGRect],
                       visibleFrames: [CGRect]) -> CGPoint? {
        guard let index = screenIndex(for: panel, screens: screens),
              index == screenIndex(for: activeWindow, screens: screens),
              visibleFrames.indices.contains(index) else { return nil }
        let visible = visibleFrames[index]
        let margin: CGFloat = 16
        let gap: CGFloat = 12
        // A maximized panel has nowhere to move. A centered window has no opposite side.
        guard panel.width > 0, panel.height > 0,
              panel.width + 2 * margin < visible.width, panel.height <= visible.height,
              abs(activeWindow.midX - visible.midX) > 24 else { return nil }
        let right = activeWindow.maxX + gap
        let left = activeWindow.minX - panel.width - gap
        let candidates = activeWindow.midX < visible.midX ? [right, left] : [left, right]
        // Do not move on top of the active window when a small display has no spare room.
        guard let x = candidates.first(where: {
            $0 >= visible.minX + margin && $0 + panel.width <= visible.maxX - margin
        }) else { return nil }
        let y = min(max(panel.minY, visible.minY), max(visible.minY, visible.maxY - panel.height))
        return CGPoint(x: x, y: y)
    }

    /// Recover a manual frame after display removal or a resolution change.
    static func restoredFrame(_ saved: CGRect, screens: [CGRect], visibleFrames: [CGRect]) -> CGRect {
        let index = screenIndex(for: saved, screens: screens) ?? 0
        guard visibleFrames.indices.contains(index) else { return saved }
        let visible = visibleFrames[index]
        var result = saved
        result.size.width = min(result.width, visible.width)
        result.size.height = min(result.height, visible.height)
        result.origin.x = min(max(result.minX, visible.minX), visible.maxX - result.width)
        result.origin.y = min(max(result.minY, visible.minY), visible.maxY - result.height)
        return result
    }
}

@MainActor
final class AutomaticPositioning {
    static let preferenceKey = "quickChat.automaticallyMoveAside"
    private weak var panel: QuickChatPanel?
    private var timer: Timer?
    private var clickMonitor: Any?
    private var activationObserver: NSObjectProtocol?
    private var pendingReposition: DispatchWorkItem?
    private var manualFrame: NSRect?
    private let defaults: UserDefaults
    private let autosaveName: String
    private let keyboardEventAge: () -> TimeInterval
    private var lastWindowScan: TimeInterval = -.infinity

    init(defaults: UserDefaults = .standard, autosaveName: String = QuickChatPanel.autosaveName,
         keyboardEventAge: @escaping () -> TimeInterval = {
             CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown)
         }) {
        self.defaults = defaults
        self.autosaveName = autosaveName
        self.keyboardEventAge = keyboardEventAge
    }

    var isEnabled: Bool { defaults.bool(forKey: Self.preferenceKey) }

    func attach(to panel: QuickChatPanel) {
        self.panel = panel
        if isEnabled { start() }
    }

    func toggle() {
        defaults.set(!isEnabled, forKey: Self.preferenceKey)
        if isEnabled { start() } else { stop() }
    }

    private func start() {
        guard let panel else { return }
        if manualFrame == nil {
            manualFrame = panel.unmaximizedFrame
            // Keep the manual frame intact through maximize/reset and crashes as well.
            if !autosaveName.isEmpty, !panel.isMaximized { panel.saveFrame(usingName: autosaveName) }
            panel.beginAutomaticPositioning()
        }
        guard timer == nil, panel.isVisible else { return }
        // Events handle clicks/app switches promptly; polling also catches keyboard
        // switches between windows in the same app, without monitoring keystrokes.
        let timer = Timer(timeInterval: 0.3, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkFallback() }
        }
        timer.tolerance = 0.08
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseUp, .rightMouseUp]) { [weak self] _ in
            // AppKit delivers global event-monitor handlers on the main thread.
            MainActor.assumeIsolated { self?.windowInteractionOccurred() }
        }
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.windowInteractionOccurred() }
        }
        moveAside()
    }

    func windowInteractionOccurred() {
        // Let the clicked window finish becoming frontmost before reading stacking order.
        guard timer != nil, pendingReposition == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.pendingReposition = nil
            guard self.timer != nil else { return }
            self.moveAside()
        }
        pendingReposition = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.02, execute: work)
    }

    private func checkFallback() {
        // Only a timestamp is read, never key codes or typed text. Keep keyboard
        // switches covered at the old rate; idle window-list scans are much rarer.
        guard let panel, panel.isVisible, !panel.isKeyWindow, panel.isOnActiveSpace,
              !panel.isMaximized else { return }
        let now = ProcessInfo.processInfo.systemUptime
        guard Self.needsFallback(now: now, lastScan: lastWindowScan, keyAge: keyboardEventAge()) else { return }
        moveAside()
    }

    static func needsFallback(now: TimeInterval, lastScan: TimeInterval, keyAge: TimeInterval) -> Bool {
        keyAge < 0.6 || now - lastScan >= 2
    }

    func resume() {
        if isEnabled { start() }
    }

    func pause() {
        pendingReposition?.cancel()
        pendingReposition = nil
        timer?.invalidate()
        timer = nil
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        clickMonitor = nil
        if let activationObserver { NSWorkspace.shared.notificationCenter.removeObserver(activationObserver) }
        activationObserver = nil
    }

    /// Also used before the panel takes focus when shown with the global shortcut.
    func moveAside(beforeShowing: Bool = false) {
        guard isEnabled, let panel,
              beforeShowing || (panel.isVisible && panel.isOnActiveSpace && !panel.isKeyWindow),
              !panel.isMaximized, NSEvent.pressedMouseButtons == 0,
              let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier,
              pid != ProcessInfo.processInfo.processIdentifier,
              let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                       kCGNullWindowID) as? [[String: Any]],
              let primary = NSScreen.screens.first else { return }
        // Keep stacking order for genuine same-app window switches, while resolving
        // URL autocomplete overlays to their enclosing window before choosing a side.
        let candidates = windows.compactMap { window -> PositioningWindowSelection.Window? in
            guard (window[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == pid,
                  (window[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
                  ((window[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1) > 0,
                  let id = (window[kCGWindowNumber as String] as? NSNumber)?.uint32Value,
                  let bounds = window[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds) else { return nil }
            return .init(id: id, bounds: frame)
        }
        lastWindowScan = ProcessInfo.processInfo.systemUptime
        guard let selected = PositioningWindowSelection.frontmost(in: candidates) else { return }
        let screens = NSScreen.screens
        let active = OppositeSidePlacement.appKitFrame(selected.bounds, primaryTop: primary.frame.maxY)
        guard let origin = OppositeSidePlacement.origin(panel: panel.frame, activeWindow: active,
                    screens: screens.map(\.frame), visibleFrames: screens.map(\.visibleFrame)),
              abs(panel.frame.minX - origin.x) > 0.5 || abs(panel.frame.minY - origin.y) > 0.5 else { return }
        // Sit beside the active window with a small gap. Never activate, reorder, or resize.
        panel.setFrameOrigin(origin)
    }

    func stop() {
        pause()
        if let panel, let manualFrame {
            let screens = NSScreen.screens
            let restored = OppositeSidePlacement.restoredFrame(manualFrame,
                screens: screens.map(\.frame), visibleFrames: screens.map(\.visibleFrame))
            panel.endAutomaticPositioning(restoring: restored, autosaveName: autosaveName)
        }
        manualFrame = nil
    }
}
