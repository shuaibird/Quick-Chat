#if DEBUG
import AppKit

@MainActor
enum PositioningSelfTest {
    static func run() -> Bool {
        var failures = 0
        func check(_ condition: Bool, _ label: String) {
            print("\(condition ? "PASS" : "FAIL") \(label)")
            if !condition { failures += 1 }
        }
        check(!AutomaticPositioning.needsFallback(now: 10, lastScan: 9.7, keyAge: 5),
              "idle fallback skips expensive window scans")
        check(AutomaticPositioning.needsFallback(now: 10, lastScan: 9.7, keyAge: 0.1),
              "recent keyboard activity retains fallback coverage")
        check(AutomaticPositioning.needsFallback(now: 10, lastScan: 8, keyAge: 5),
              "idle fallback still detects programmatic window changes")
        typealias Window = PositioningWindowSelection.Window
        let browserLeft = Window(id: 1, bounds: CGRect(x: 73, y: 30, width: 1244, height: 1188))
        let browserRight = Window(id: 2, bounds: CGRect(x: 1317, y: 30, width: 1244, height: 1188))
        let suggestions = Window(id: 3, bounds: CGRect(x: 190, y: 80, width: 960, height: 220))
        check(PositioningWindowSelection.frontmost(in: [suggestions, browserLeft, browserRight]) == browserLeft,
              "URL suggestions resolve to left browser window")
        check(PositioningWindowSelection.frontmost(in: [browserLeft, browserRight]) == browserLeft,
              "dismissing URL suggestions keeps the same target")
        let rightSuggestions = Window(id: 4, bounds: CGRect(x: 1420, y: 80, width: 960, height: 220))
        check(PositioningWindowSelection.frontmost(in: [rightSuggestions, browserRight, browserLeft]) == browserRight,
              "URL suggestions resolve to right browser window")
        let tooltip = Window(id: 5, bounds: CGRect(x: 83, y: 41, width: 66, height: 20))
        check(PositioningWindowSelection.frontmost(in: [tooltip, browserLeft]) == browserLeft,
              "tiny Chrome tooltips do not hide the underlying target")
        check(PositioningWindowSelection.frontmost(in: [browserRight, browserLeft]) == browserRight,
              "genuine same-app window switching still changes the target")
        let overlapping = Window(id: 6, bounds: CGRect(x: 190, y: 80, width: 960, height: 800))
        check(PositioningWindowSelection.frontmost(in: [overlapping, browserLeft]) == overlapping,
              "ordinary tall foreground windows remain independent")
        let shortDocument = Window(id: 9, bounds: CGRect(x: 190, y: 80, width: 600, height: 400))
        check(PositioningWindowSelection.frontmost(in: [shortDocument, browserLeft]) == shortDocument,
              "compact document windows are not mistaken for wide autocomplete overlays")
        let lowerWindow = Window(id: 7, bounds: CGRect(x: 190, y: 500, width: 800, height: 400))
        check(PositioningWindowSelection.frontmost(in: [lowerWindow, browserLeft]) == lowerWindow,
              "small windows away from the top overlay region remain independent")
        let standalone = Window(id: 8, bounds: CGRect(x: 190, y: 80, width: 960, height: 220))
        check(PositioningWindowSelection.frontmost(in: [standalone]) == standalone,
              "short standalone windows are not discarded without an enclosing parent")
        check(PositioningWindowSelection.frontmost(in: []) == nil, "missing window list is safe")
        let screen = CGRect(x: 0, y: 0, width: 2560, height: 1440)
        let visible = CGRect(x: 64, y: 0, width: 2496, height: 1416)
        let other = CGRect(x: -1920, y: 240, width: 1920, height: 1080)
        let panel = CGRect(x: 900, y: 160, width: 420, height: 560)
        let left = CGRect(x: 64, y: 80, width: 1200, height: 1300)
        let right = CGRect(x: 1300, y: 80, width: 1200, height: 1300)
        func place(_ active: CGRect, _ chat: CGRect? = nil) -> CGPoint? {
            OppositeSidePlacement.origin(panel: chat ?? panel, activeWindow: active,
                screens: [screen, other], visibleFrames: [visible, other])
        }
        check(place(left) == CGPoint(x: 1276, y: 160), "left window puts chat 12 pt beside its RIGHT edge; preserves height")
        check(place(right) == CGPoint(x: 868, y: 160), "right window puts chat 12 pt beside its LEFT edge")
        check(place(CGRect(x: 100, y: 40, width: 500, height: 900))?.x == 612,
              "narrow window uses its own edge, not the screen edge")
        check(place(CGRect(x: 1200, y: 40, width: 1300, height: 900),
                    CGRect(x: 100, y: 160, width: 1200, height: 560)) == nil,
              "no room beside active window means no automatic move")
        check(place(other) == nil, "other monitor leaves chat alone")
        check(place(visible) == nil, "centered/full-width window leaves chat alone")
        check(place(CGRect(x: 0, y: 0, width: 2600, height: 800)) == nil, "center dead zone avoids jitter")
        check(place(left, visible) == nil, "maximized-size chat stays put")
        let below = CGRect(x: 800, y: -300, width: 420, height: 560)
        check(place(left, below)?.y == 0, "keeps chat above bottom screen edge")
        let above = CGRect(x: 800, y: 1100, width: 420, height: 560)
        check(place(left, above)?.y == 856, "keeps chat below menu bar")
        let converted = OppositeSidePlacement.appKitFrame(CGRect(x: -1600, y: 120, width: 900, height: 600), primaryTop: 1440)
        check(converted == CGRect(x: -1600, y: 720, width: 900, height: 600), "Quartz coordinates convert on offset monitors")
        let otherChat = CGRect(x: -1500, y: 400, width: 420, height: 560)
        check(place(left, otherChat) == nil, "chat on second monitor ignores primary monitor")
        let otherLeft = CGRect(x: -1920, y: 300, width: 800, height: 900)
        check(place(otherLeft, otherChat) == CGPoint(x: -1108, y: 400), "negative-coordinate monitor uses active window edge")
        check(OppositeSidePlacement.screenIndex(for: CGRect(x: -100, y: 400, width: 1000, height: 600),
                    screens: [screen, other]) == 0, "spanning window uses monitor with largest overlap")
        check(OppositeSidePlacement.screenIndex(for: .zero, screens: []) == nil, "missing screens are safe")
        check(OppositeSidePlacement.screenIndex(for: left, screens: [screen, screen]) == 0,
              "mirrored displays select a consistent display")

        // All dimensions are AppKit points, independent of Retina backing scale.
        for size in [CGSize(width: 1024, height: 768), CGSize(width: 1280, height: 720),
                     CGSize(width: 1440, height: 900), CGSize(width: 1920, height: 1080),
                     CGSize(width: 2560, height: 1440), CGSize(width: 3840, height: 2160),
                     CGSize(width: 900, height: 1440)] {
            let display = CGRect(origin: .zero, size: size)
            let usable = CGRect(x: 64, y: 48, width: size.width - 64, height: size.height - 72)
            let chat = CGRect(x: 200, y: 64, width: 420, height: 560)
            let windowWidth = usable.width * 0.44
            let lhs = CGRect(x: usable.minX, y: 48, width: windowWidth, height: usable.height)
            let rhs = CGRect(x: usable.maxX - windowWidth, y: 48, width: windowWidth, height: usable.height)
            let onRight = OppositeSidePlacement.origin(panel: chat, activeWindow: lhs,
                screens: [display], visibleFrames: [usable])
            let onLeft = OppositeSidePlacement.origin(panel: chat, activeWindow: rhs,
                screens: [display], visibleFrames: [usable])
            check(onRight?.x == lhs.maxX + 12 && onLeft?.x == rhs.minX - chat.width - 12,
                  "single display \(Int(size.width))×\(Int(size.height)): gap beside both windows")
        }

        let laptop = CGRect(x: 0, y: 0, width: 1280, height: 800)
        let laptopVisible = CGRect(x: 0, y: 48, width: 1280, height: 728)
        let laptopChat = CGRect(x: 300, y: 100, width: 420, height: 560)
        check(OppositeSidePlacement.origin(panel: laptopChat,
            activeWindow: CGRect(x: 0, y: 48, width: 1000, height: 728),
            screens: [laptop], visibleFrames: [laptopVisible]) == nil,
            "single laptop display with a wide window does not introduce overlap")
        check(place(left, CGRect(x: 900, y: 0, width: 420, height: 1600)) == nil,
              "panel taller than display stays put")

        for secondary in [CGRect(x: -1920, y: 0, width: 1920, height: 1080),
                          CGRect(x: 2560, y: 240, width: 1920, height: 1080),
                          CGRect(x: 0, y: 1440, width: 1920, height: 1080),
                          CGRect(x: 0, y: -1080, width: 1920, height: 1080)] {
            check(OppositeSidePlacement.origin(panel: panel, activeWindow: secondary,
                screens: [screen, secondary], visibleFrames: [visible, secondary]) == nil,
                "secondary display at \(secondary.origin) leaves primary chat alone")
            let secondaryChat = CGRect(x: secondary.midX, y: secondary.minY + 100, width: 420, height: 560)
            let secondaryWindow = CGRect(x: secondary.minX, y: secondary.minY,
                                          width: 800, height: secondary.height)
            check(OppositeSidePlacement.origin(panel: secondaryChat, activeWindow: secondaryWindow,
                screens: [screen, secondary], visibleFrames: [visible, secondary])?.x == secondaryWindow.maxX + 12,
                "chat already on secondary display at \(secondary.origin) stays beside its window")
        }

        let removedDisplayFrame = CGRect(x: -1600, y: 200, width: 420, height: 560)
        let recovered = OppositeSidePlacement.restoredFrame(removedDisplayFrame,
            screens: [laptop], visibleFrames: [laptopVisible])
        check(laptopVisible.contains(recovered) && recovered.size == removedDisplayFrame.size,
              "disable after display removal restores manual panel onto remaining display")
        let oversized = OppositeSidePlacement.restoredFrame(screen,
            screens: [laptop], visibleFrames: [laptopVisible])
        check(oversized == laptopVisible, "restore after resolution reduction fits remaining visible area")
        check(OppositeSidePlacement.restoredFrame(panel, screens: [screen], visibleFrames: [visible]) == panel,
              "ordinary restore keeps exact manual frame")

        // Isolated preferences and no frame-autosave name: never touches the user's settings.
        let suite = "QuickChat.PositioningTest.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let tracker = AutomaticPositioning(defaults: defaults, autosaveName: "")
        let window = QuickChatPanel(contentRect: panel)
        let original = window.frame
        tracker.attach(to: window)
        check(!tracker.isEnabled, "feature is opt-in")
        tracker.toggle()
        check(tracker.isEnabled, "toggle enables tracking")
        check(window.isAutomaticallyPositioned && window.frameAutosaveName.isEmpty,
              "automatic positioning suspends frame autosave")
        window.toggleMaximize()
        window.toggleMaximize()
        check(window.isAutomaticallyPositioned && window.frameAutosaveName.isEmpty,
              "maximize and restore cannot overwrite the manual frame")
        window.resetSize()
        check(window.frameAutosaveName.isEmpty, "reset size keeps frame autosave suspended")
        window.setFrameOrigin(CGPoint(x: 16, y: 200))
        tracker.toggle()
        check(!tracker.isEnabled && window.frame == original, "turning off restores exact original frame")
        check(!window.isAutomaticallyPositioned, "turning off returns frame ownership to panel")
        tracker.toggle()
        window.setFrameOrigin(CGPoint(x: 16, y: 200))
        tracker.stop()
        check(window.frame == original && tracker.isEnabled, "quit restores frame and remembers enabled preference")
        tracker.attach(to: window)
        tracker.stop()
        check(window.frame == original, "tracking restarts safely after teardown")
        window.toggleMaximize()
        tracker.attach(to: window)
        tracker.toggle()
        check(window.frame == original && !window.isMaximized,
              "enabling while maximized still restores the original normal frame")
        window.orderOut(nil)
        print("Positioning suite: \(failures) failures")
        return failures == 0
    }
}
#endif
