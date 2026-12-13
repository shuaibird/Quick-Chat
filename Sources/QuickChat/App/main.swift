import AppKit

MainActor.assumeIsolated {
    #if POSITIONING_BENCHMARK
    if let fixture = ProcessInfo.processInfo.environment["QUICKCHAT_LIVE_FIXTURE"] {
        PositioningLiveTest.run(fixturePath: fixture)
    }
    #endif
    #if DEBUG
    if let fixture = ProcessInfo.processInfo.environment["QUICKCHAT_LIVE_FIXTURE"] {
        PositioningLiveTest.run(fixturePath: fixture)
    }
    if ProcessInfo.processInfo.environment["QUICKCHAT_SELFTEST"] == "positioning" {
        _ = NSApplication.shared
        exit(PositioningSelfTest.run() ? 0 : 1)
    }
    if ProcessInfo.processInfo.environment["QUICKCHAT_SELFTEST"] == "keymap" {
        exit(KeymapSelfTest.run() ? 0 : 1)
    }
    // Opens Quick Chat panel without enabling any feature (no keymap changes).
    if ProcessInfo.processInfo.environment["QUICKCHAT_DEBUG"] == "panel" {
        EditMenu.install()
        let chat = QuickChatController()
        DispatchQueue.main.async { chat.show() }
        NSApplication.shared.setActivationPolicy(.accessory)
        withExtendedLifetime(chat) { NSApplication.shared.run() }
    }
    #endif

    LegacyCleanup.run()

    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory) // menu-bar only (LSUIElement is also set in Info.plist)
    EditMenu.install()
    withExtendedLifetime(delegate) { app.run() }
}
