import AppKit

@main @MainActor
struct NotchFullScreenHarness {
    static func settle(_ seconds: TimeInterval = 0.7) {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            while let event = NSApp.nextEvent(matching: .any, until: Date(), inMode: .default, dequeue: true) {
                NSApp.sendEvent(event)
            }
            RunLoop.current.run(until: min(end, Date().addingTimeInterval(0.02)))
        }
    }

    static func testGeometry() {
        let screen = CGRect(x: -1470, y: -176, width: 1470, height: 956)
        precondition(ImmersiveFullScreenMonitor.quartzFrame(
            CGRect(x: -1470, y: 120, width: 1470, height: 956), primaryTop: 900) == screen)
        precondition(ImmersiveFullScreenMonitor.windowCoversScreen(screen, screen: screen, topInset: 32))
        precondition(ImmersiveFullScreenMonitor.windowCoversScreen(
            CGRect(x: -1470, y: -144, width: 1470, height: 924), screen: screen, topInset: 32))
        // A maximized window leaves the Dock; a regular window leaves the menu bar.
        precondition(!ImmersiveFullScreenMonitor.windowCoversScreen(
            CGRect(x: -1470, y: -144, width: 1470, height: 880), screen: screen, topInset: 32))
        precondition(!ImmersiveFullScreenMonitor.windowCoversScreen(
            CGRect(x: -1470, y: -119, width: 1470, height: 899), screen: screen, topInset: 32))
        precondition(!ImmersiveFullScreenMonitor.windowCoversScreen(
            CGRect(x: 0, y: 0, width: 1600, height: 900), screen: screen, topInset: 32))
        var info: [String: Any] = [kCGWindowLayer as String: 0, kCGWindowAlpha as String: 1.0,
                                   kCGWindowBounds as String: screen.dictionaryRepresentation]
        precondition(ImmersiveFullScreenMonitor.isFullScreenWindow(info, screen: screen, topInset: 32))
        info[kCGWindowLayer as String] = Int(CGWindowLevelForKey(.floatingWindow))
        precondition(ImmersiveFullScreenMonitor.isFullScreenWindow(info, screen: screen, topInset: 32))
        info[kCGWindowLayer as String] = 20
        precondition(!ImmersiveFullScreenMonitor.isFullScreenWindow(info, screen: screen, topInset: 32))
        info[kCGWindowLayer as String] = 0
        info[kCGWindowAlpha as String] = 0.0
        precondition(!ImmersiveFullScreenMonitor.isFullScreenWindow(info, screen: screen, topInset: 32))
        let menu: [String: Any] = [kCGWindowLayer as String: 26, kCGWindowAlpha as String: 0.0,
                                   kCGWindowBounds as String: CGRect(x: screen.minX, y: screen.minY,
                                                                     width: screen.width, height: 37).dictionaryRepresentation]
        let inset = ImmersiveFullScreenMonitor.topInset(screen: screen, cameraHeight: 32, windows: [menu])
        precondition(inset == 37)
        precondition(ImmersiveFullScreenMonitor.topInset(screen: screen, cameraHeight: 0, windows: [menu]) == 0)
        precondition(ImmersiveFullScreenMonitor.windowCoversScreen(
            CGRect(x: screen.minX, y: screen.minY + 37, width: screen.width, height: screen.height - 37),
            screen: screen, topInset: inset))
        precondition(!ImmersiveFullScreenMonitor.windowCoversScreen(
            CGRect(x: screen.minX, y: screen.minY + 38, width: screen.width, height: screen.height - 38),
            screen: screen, topInset: inset))
        print("PASS: full-screen geometry, camera exclusion, offset displays, maximized windows and system overlays")
    }

    static func testMonitor() {
        let workspace = NotificationCenter()
        var fullScreen = true
        var changes: [Bool] = []
        weak var released: ImmersiveFullScreenMonitor?
        autoreleasepool {
            let monitor = ImmersiveFullScreenMonitor(camera: .zero, workspace: workspace,
                                                detect: { fullScreen }, onChange: { changes.append($0) })
            released = monitor
            monitor.start()
            precondition(changes == [true], "starting inside full screen must suppress synchronously")
            workspace.post(name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
            settle(0.1)
            precondition(changes == [true])
            fullScreen = false
            workspace.post(name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
            settle(0.1)
            precondition(changes == [true, false])
            fullScreen = true
            settle()
            precondition(changes == [true, false, true], "borderless video changes need timer detection")
            monitor.stop()
            fullScreen = false
            workspace.post(name: NSWorkspace.didActivateApplicationNotification, object: nil)
            settle()
            precondition(changes == [true, false, true] && !monitor.isMonitoring)
            monitor.start()
            fullScreen = true
            workspace.post(name: NSWorkspace.didWakeNotification, object: nil)
            settle(0.1)
            precondition(changes == [true, false, true, true])
        }
        precondition(released == nil, "monitor retained by timer or notification subscriptions")
        print("PASS: synchronous suppression, Space changes, polling, stop, wake and monitor release")
    }

    static func main() {
        setbuf(stdout, nil)
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        testGeometry()
        testMonitor()
        guard let screen = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.screens.first else {
            print("SKIP: actual window tests require a logged-in desktop")
            return
        }
        let frame = screen.frame
        // Exercise the actual panel even when the test machine has no camera cutout.
        let top = max(32, screen.safeAreaInsets.top)
        // A running copy of the app can restore its own panel above this test
        // after a Space switch. Keep both windows independently hittable.
        let running = !NSRunningApplication.runningApplications(withBundleIdentifier: "com.marguerite.imaotobar").isEmpty
        let center = frame.midX + (running && frame.width >= 1100 ? 300 : 0)
        let layout = NotchLayout(screen: frame, top: top,
                                left: CGRect(x: frame.minX, y: frame.maxY - top,
                                             width: center - frame.minX - 90, height: top),
                                right: CGRect(x: center + 90, y: frame.maxY - top,
                                              width: frame.maxX - center - 90, height: top))!
        let provider = FullScreenMediaProvider()
        let manager = NowPlayingManager(provider: provider)
        let settings = AppSettings(transientDisplayMode: .title)
        settings.audioQualityRecognitionEnabled = true
        let quality = AudioQualityManager(mediaManager: manager, settings: settings,
                                         provider: FullScreenQualityProvider(), isAccessibilityTrusted: { false })
        let track = MediaInfo(id: "fullscreen", title: "Full screen test", artist: nil, album: nil,
                              application: .appleMusic, playbackState: .playing)
        provider.onMediaChanged?(track)
        var captures = 0
        let spectrum = SpectrumSession(resolve: { _ in 123 }) { _, publish in
            captures += 1
            publish([0.1, 0.2, 0.3, 0.2, 0.1])
            try await Task.sleep(for: .seconds(60))
        }
        var simulatedFullScreen = true
        let panel = NotchPanel(layout: layout, manager: manager, settings: settings,
                               quality: quality, spectrum: spectrum, fullScreenCheck: { simulatedFullScreen })
        defer { panel.detach() }
        panel.present()
        settle(0.1)
        precondition(panel.isPresenting && panel.isSuppressedForFullScreen && !panel.isVisible && captures == 0)
        simulatedFullScreen = false
        settle()
        precondition(panel.isVisible && !panel.isSuppressedForFullScreen && captures == 1)
        panel.setExpanded(true)
        settle(0.55)
        guard let explanation = panel.infoButton else { fatalError("missing quality explanation control") }
        explanation.toggleExplanation()
        // AppKit can finish presenting on a later run-loop turn under load.
        let deadline = ProcessInfo.processInfo.systemUptime + 2
        settle(0.3)
        while explanation.popoverWindow?.isVisible != true && ProcessInfo.processInfo.systemUptime < deadline {
            settle(0.05)
        }
        precondition(explanation.popoverWindow?.isVisible == true, "explanation must be open before full screen")
        simulatedFullScreen = true
        settle()
        precondition(!panel.isVisible && panel.isPresenting && panel.ignoresMouseEvents)
        precondition(panel.infoButton?.popoverWindow == nil && spectrum.meter.levels.allSatisfy { $0 == 0 })
        provider.onMediaChanged?(track.replacingPlaybackState(with: .paused))
        simulatedFullScreen = false
        settle()
        precondition(panel.isVisible && panel.frame == layout.compactPanel && captures == 1)
        provider.onMediaChanged?(track)
        settle(0.1)
        precondition(captures == 2)
        simulatedFullScreen = true
        settle()
        var retracted = false
        panel.retract { retracted = true }
        simulatedFullScreen = false
        settle()
        precondition(retracted && !panel.isPresenting && !panel.isVisible && captures == 2)
        panel.present()
        settle(0.1)
        precondition(panel.isVisible && captures == 3)
        panel.detach()
        print("PASS: start hidden, capture suspension, explanation dismissal, paused restore and retract while hidden")

        let actual = NotchPanel(layout: layout, manager: manager, settings: settings,
                                quality: quality, spectrum: spectrum)
        actual.present()
        defer { actual.detach() }
        settle(0.2)
        precondition(actual.isVisible)
        let strips = ImmersiveDisplay.connected.filter { $0.layout.transparent && !screen.frame.contains($0.layout.camera) }.map { display in
            NotchPanel(layout: display.layout, manager: manager, settings: settings,
                       quality: quality, spectrum: spectrum)
        }
        strips.forEach { $0.present() }
        defer { strips.forEach { $0.detach() } }
        testBorderless(actual, on: screen)
        for other in NSScreen.screens where other.frame != screen.frame {
            testBorderless(actual, on: other, shouldHide: false)
        }
        testNative(actual, on: screen)
        for other in NSScreen.screens where other.frame != screen.frame {
            testNative(actual, on: other, shouldHide: false)
        }
        print("PASS: actual window detection on \(NSScreen.screens.count) display(s)")
    }

    static func testBorderless(_ panel: NotchPanel, on screen: NSScreen, shouldHide: Bool = true) {
        let window = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.backgroundColor = .black
        window.orderFrontRegardless()
        defer { window.close() }
        settle()
        precondition(panel.isSuppressedForFullScreen == shouldHide && panel.isVisible != shouldHide,
                     "borderless full screen must affect only its own display")
        for strip in NSApp.windows.compactMap({ $0 as? NotchPanel }) where strip.layout.transparent && strip.isPresenting {
            let covered = screen.frame.contains(strip.layout.camera)
            precondition(strip.isSuppressedForFullScreen == covered && strip.isVisible != covered)
        }
        precondition(wingHit(panel) != shouldHide, "only the non-full-screen display should retain an interactive notch")
        window.orderOut(nil)
        settle()
        precondition(panel.isVisible && !panel.isSuppressedForFullScreen)
        print("PASS: borderless full screen hide=\(shouldHide), restored after exit")
    }

    static func testNative(_ panel: NotchPanel, on screen: NSScreen, shouldHide: Bool = true) {
        let prior = NSWorkspace.shared.frontmostApplication
        let window = NSWindow(contentRect: CGRect(x: screen.frame.midX - 240, y: screen.frame.midY - 140,
                                                  width: 480, height: 280),
                              styleMask: [.titled, .resizable, .closable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.collectionBehavior = .fullScreenPrimary
        defer {
            window.close()
            if NSApp.isActive { prior?.activate(options: []) }
        }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        settle(0.4)
        // AppKit can constrain a newly ordered titled window onto the main
        // display. Place it again after ordering, before choosing its Space.
        window.setFrameOrigin(CGPoint(x: screen.frame.midX - window.frame.width / 2,
                                      y: screen.frame.midY - window.frame.height / 2))
        settle(0.2)
        precondition(window.screen?.frame == screen.frame, "test window must be on the intended display")
        window.toggleFullScreen(nil)
        settle(2)
        let fullScreen = window.styleMask.contains(.fullScreen) && window.isOnActiveSpace
        let hidden = panel.isSuppressedForFullScreen == shouldHide && panel.isVisible != shouldHide && wingHit(panel) != shouldHide
        if !hidden {
            print("native mismatch target=\(screen.frame) actual=\(window.frame) panelVisible=\(panel.isVisible) suppressed=\(panel.isSuppressedForFullScreen)")
            let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                    kCGNullWindowID) as? [[String: Any]] ?? []
            for info in windows {
                guard let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                      let rect = CGRect(dictionaryRepresentation: bounds), rect.width > 1000 else { continue }
                print("window bounds=\(rect) layer=\(info[kCGWindowLayer as String] ?? "nil") alpha=\(info[kCGWindowAlpha as String] ?? "nil")")
            }
        }
        // Always leave full screen before reporting an assertion failure.
        if window.styleMask.contains(.fullScreen) {
            window.toggleFullScreen(nil)
            settle(2)
        }
        precondition(fullScreen, "test window did not enter a full-screen Space")
        precondition(hidden, "native full screen must affect only its own display")
        precondition(panel.isVisible && !panel.isSuppressedForFullScreen)
        print("PASS: native full screen hide=\(shouldHide), restored after exit")
    }

    static func wingHit(_ panel: NotchPanel) -> Bool {
        let point = NSPoint(x: panel.layout.camera.minX - 15, y: panel.layout.camera.midY)
        let number = NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: 0)
        if panel.isVisible && number != panel.windowNumber {
            print("Hit mismatch \(point), panel \(panel.frame) expected \(panel.windowNumber) got \(number), ignores \(panel.ignoresMouseEvents)")
        }
        return number == panel.windowNumber
    }
}

@MainActor
private final class FullScreenMediaProvider: MediaProvider {
    let identifier = "full-screen-test"
    var onMediaChanged: ((MediaInfo?) -> Void)?
    var onIssuesChanged: (([MediaSource: MediaIssue]) -> Void)?
    func startMonitoring() {}
    func stopMonitoring() {}
}

private struct FullScreenQualityProvider: AudioQualityProvider {
    let identifier = "full-screen-test"
    func currentQuality(for mediaInfo: MediaInfo) async -> AudioQualityProviderResult {
        .unavailable(.noCurrentMedia)
    }
}
