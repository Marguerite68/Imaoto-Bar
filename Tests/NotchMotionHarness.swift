import AppKit
import QuartzCore

// Display-link intervals measure main-thread responsiveness, not GPU frame delivery.
@available(macOS 14.0, *)
@MainActor
private final class MotionProbe: NSObject {
    private var previous: CFTimeInterval?
    private var intervals: [Double] = []

    @objc func tick(_ link: CADisplayLink) {
        let now = CACurrentMediaTime()
        if let previous { intervals.append((now - previous) * 1000) }
        previous = now
    }

    func report() {
        let sorted = intervals.sorted()
        precondition(!sorted.isEmpty, "No display-link callbacks")
        print(String(format: "callbacks=%d median=%.2fms p95=%.2fms max=%.2fms over50ms=%d",
                     sorted.count, sorted[sorted.count / 2], sorted[sorted.count * 95 / 100],
                     sorted.last!, sorted.filter { $0 > 50 }.count))
    }
}

@main @MainActor
struct NotchMotionHarness {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        guard #available(macOS 14.0, *), let layout = NotchLayout.current else {
            print("SKIP: requires a notched display and macOS 14 or later")
            return
        }
        let provider = MotionProvider()
        let manager = NowPlayingManager(provider: provider)
        let settings = AppSettings(transientDisplayMode: .title)
        let quality = AudioQualityManager(mediaManager: manager, settings: settings,
                                          provider: MotionQuality(), isAccessibilityTrusted: { false })
        let spectrum = SpectrumSession()
        let panel = NotchPanel(layout: layout, manager: manager, settings: settings,
                               quality: quality, spectrum: spectrum)
        let probe = MotionProbe()
        let link = panel.displayLink(target: probe, selector: #selector(MotionProbe.tick(_:)))
        let focus = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let url = URL(fileURLWithPath: "Resources/ImaotoBar.icns")
        provider.onMediaChanged?(MediaInfo(id: "motion", title: "ImaotoBar", artist: nil, album: nil,
                                            artworkURL: url, application: .appleMusic, playbackState: .paused))
        func settle(_ delay: Double) {
            RunLoop.current.run(until: Date().addingTimeInterval(delay))
        }
        panel.present()
        settle(0.6)
        print("screens=\(NSScreen.screens.count) notch=\(layout.camera) scale=\(panel.backingScaleFactor)")
        link.add(to: .main, forMode: .common)
        defer { link.invalidate(); panel.detach() }
        for round in 0..<12 {
            autoreleasepool {
                panel.setExpanded(true)
                if round.isMultiple(of: 3) {
                    settle(0.08)
                    panel.setExpanded(false)
                    settle(0.06)
                    panel.setExpanded(true)
                }
                settle(0.55)
                precondition(panel.frame == layout.expandedPanel && !panel.isKeyWindow)
                panel.setExpanded(false)
                settle(0.58)
                precondition(panel.frame == layout.compactPanel)
            }
        }
        probe.report()
        print("focusUnchanged=\(focus == NSWorkspace.shared.frontmostApplication?.processIdentifier)")
        if CommandLine.arguments.contains("--fullscreen") {
            link.invalidate()
            probeFullScreen(panel)
        }
    }

    // Optional because the full-screen transition temporarily switches desktops.
    private static func probeFullScreen(_ panel: NotchPanel) {
        let prior = NSWorkspace.shared.frontmostApplication
        let camera = panel.layout.camera
        let window = NSWindow(contentRect: NSRect(x: camera.midX - 240, y: camera.minY - 400,
                                                  width: 480, height: 280),
                              styleMask: [.titled, .resizable, .closable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.title = "ImaotoBar"
        window.collectionBehavior = [.fullScreenPrimary]
        window.backgroundColor = .windowBackgroundColor
        defer {
            window.close()
            if NSApp.isActive { prior?.activate(options: []) }
        }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        RunLoop.current.run(until: Date().addingTimeInterval(0.4))
        window.setFrameOrigin(NSPoint(x: camera.midX - window.frame.width / 2, y: camera.minY - 400))
        RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        window.toggleFullScreen(nil)
        RunLoop.current.run(until: Date().addingTimeInterval(2))
        let fullScreen = window.styleMask.contains(.fullScreen) && window.isOnActiveSpace
        let hit = NSWindow.windowNumber(at: NSPoint(x: camera.minX - 20, y: camera.midY),
                                       belowWindowWithWindowNumber: 0) == panel.windowNumber
        let hidden = panel.isSuppressedForFullScreen && !panel.isVisible && !hit
        print("fullscreen=\(fullScreen) suppressed=\(panel.isSuppressedForFullScreen) wingHit=\(hit)")
        if window.styleMask.contains(.fullScreen) {
            window.toggleFullScreen(nil)
            RunLoop.current.run(until: Date().addingTimeInterval(2))
        }
        print("returned=\(!window.styleMask.contains(.fullScreen)) frameRestored=\(panel.frame == panel.layout.compactPanel)")
        precondition(fullScreen && hidden, "notch must hide during native full screen")
        precondition(panel.isVisible && !panel.isSuppressedForFullScreen, "notch must restore after exiting full screen")
    }
}

@MainActor
private final class MotionProvider: MediaProvider {
    let identifier = "motion"
    var onMediaChanged: ((MediaInfo?) -> Void)?
    var onIssuesChanged: (([MediaSource: MediaIssue]) -> Void)?
    func startMonitoring() {}
    func stopMonitoring() {}
}

private struct MotionQuality: AudioQualityProvider {
    let identifier = "motion"
    func currentQuality(for mediaInfo: MediaInfo) async -> AudioQualityProviderResult {
        .unavailable(.noCurrentMedia)
    }
}
