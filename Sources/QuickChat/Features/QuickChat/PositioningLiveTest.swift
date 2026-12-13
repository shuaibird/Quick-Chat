#if DEBUG || POSITIONING_BENCHMARK
import AppKit

@MainActor
enum PositioningLiveTest {
    static func run(fixturePath: String) {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let previousApp = NSWorkspace.shared.frontmostApplication
        guard let screen = NSScreen.screens.first else { exit(1) }
        let visible = screen.visibleFrame
        let suite = "QuickChat.LiveTest.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.set(true, forKey: AutomaticPositioning.preferenceKey)
        let chat = QuickChatPanel(contentRect: CGRect(x: visible.midX - 210, y: visible.minY + 40,
                                                      width: 420, height: 560))
        chat.setFrameOrigin(CGPoint(x: visible.midX - 210, y: visible.minY + 40))
        let original = chat.frame
        let tracker = AutomaticPositioning(defaults: defaults, autosaveName: "", keyboardEventAge: { 0 })
        tracker.attach(to: chat)
        let fixture = Process()
        fixture.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        fixture.arguments = ["-W", "-n", fixturePath]
        let timingPath = ProcessInfo.processInfo.environment["QUICKCHAT_LIVE_TIMING_LOG"]
        if let timingPath { fixture.arguments! += ["--args", timingPath] }
        var measured = Set<Double>()
        var signalled = Set<Double>()
        let timingTimer = timingPath.map { path in
            Timer.scheduledTimer(withTimeInterval: 0.005, repeats: true) { _ in
                MainActor.assumeIsolated {
                    guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
                          let sample = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                          let time = sample["time"] as? Double, !measured.contains(time),
                          let edge = sample["edge"] as? Double,
                          let side = sample["side"] as? String else { return }
                    if ProcessInfo.processInfo.environment["QUICKCHAT_SIMULATE_INTERACTION"] == "1",
                       signalled.insert(time).inserted {
                        tracker.windowInteractionOccurred()
                    }
                    let actual = side == "right" ? chat.frame.minX : chat.frame.maxX
                    guard abs(actual - edge) < 1 else { return }
                    measured.insert(time)
                    let ms = (ProcessInfo.processInfo.systemUptime - time) * 1000
                    print(String(format: "TIMING window switch to %@: %.1f ms", side, ms))
                }
            }
        }
        // Launch after this test app finishes launching, so its initial activation
        // cannot arrive late and steal focus back from the fixture.
        DispatchQueue.main.async {
            chat.orderFrontRegardless()
            tracker.resume()
            do { try fixture.run() } catch { print("FAIL fixture launch: \(error)"); exit(1) }
        }
        var failures = 0
        var rightSideX: CGFloat?
        var leftSideX: CGFloat?
        func frontBounds() -> CGRect? {
            let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier
            let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
            guard let front = windows.first(where: {
                ($0[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == pid &&
                ($0[kCGWindowLayer as String] as? NSNumber)?.intValue == 0
            }), let bounds = front[kCGWindowBounds as String] as? NSDictionary else { return nil }
            return CGRect(dictionaryRepresentation: bounds)
        }
        func check(_ condition: Bool, _ label: String) {
            print("\(condition ? "PASS" : "FAIL") \(label)")
            if !condition {
                failures += 1
                print("  panel=\(chat.frame) visible=\(chat.isVisible) onSpace=\(chat.isOnActiveSpace) key=\(chat.isKeyWindow)")
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            check(frontBounds().map { abs(chat.frame.minX - ($0.maxX + 12)) < 1 } == true,
                  "live left window places chat 12 pt beyond its right edge")
            check(!chat.isKeyWindow, "automatic move does not steal keyboard focus")
            rightSideX = chat.frame.minX
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
            check(rightSideX == chat.frame.minX, "left browser-style suggestions do not move chat onto active window")
            check(frontBounds().map { $0.height <= 200 } == true, "left suggestions are actually the topmost layer-zero window")
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.8) {
            check(frontBounds().map { abs(chat.frame.maxX - ($0.minX - 12)) < 1 } == true,
                  "live right window in SAME app places chat 12 pt before its left edge")
            leftSideX = chat.frame.minX
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.6) {
            check(leftSideX == chat.frame.minX, "right browser-style suggestions do not move chat onto active window")
            check(frontBounds().map { $0.height <= 200 } == true, "right suggestions are actually the topmost layer-zero window")
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4.8) {
            if NSScreen.screens.count > 1 {
                check(leftSideX == chat.frame.minX,
                      "live other monitor leaves floating chat on its original monitor")
                let activeScreen = frontBounds().flatMap {
                    OppositeSidePlacement.screenIndex(for: OppositeSidePlacement.appKitFrame($0,
                        primaryTop: screen.frame.maxY), screens: NSScreen.screens.map(\.frame))
                }
                check(activeScreen.map { $0 != 0 } == true, "fixture actually activated a window on another monitor")
            } else {
                print("SKIP physical other-monitor check: one display connected")
            }
            tracker.toggle()
            check(chat.frame == original, "live toggle restores original frame")
            check(chat.isVisible && chat.level == .floating && !chat.hidesOnDeactivate,
                  "floating and always-visible behavior preserved")
            chat.orderOut(nil)
            timingTimer?.invalidate()
            defaults.removePersistentDomain(forName: suite)
            if fixture.isRunning { fixture.terminate() }
            previousApp?.activate()
            print("\(failures == 0 ? "PASS" : "FAIL") live positioning: \(failures) failures; \(NSScreen.screens.count) monitors")
            exit(failures == 0 ? 0 : 1)
        }
        withExtendedLifetime((tracker, chat, fixture)) { app.run() }
    }
}
#endif
