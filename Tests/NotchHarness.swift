import AppKit

@main @MainActor
struct NotchHarness {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let screen = CGRect(x: -1470, y: 120, width: 1470, height: 956)
        let left = CGRect(x: -1470, y: 1044, width: 646, height: 32)
        let right = CGRect(x: -645, y: 1044, width: 645, height: 32)
        precondition(NotchLayout(screen: screen, top: 0, left: nil, right: nil) == nil)
        let sample = NotchLayout(screen: screen, top: 32, left: left, right: right)!
        precondition(sample.camera == CGRect(x: -824, y: 1044, width: 179, height: 32))
        precondition(sample.panel.midX == sample.camera.midX && sample.panel.maxY == screen.maxY)
        for t in stride(from: CGFloat(0), through: 1.05, by: 0.05) {
            let bounds = sample.outline(expansion: t).boundingBoxOfPath
            precondition(abs(bounds.midX - sample.panel.width / 2) < 0.001)
            precondition(abs(bounds.minY) < 0.001 && bounds.maxY <= sample.panel.height)
        }
        let suite = "NotchTest-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: defaults)
        precondition(settings.presentationMode == .toolbar)
        settings.presentationMode = .notch
        precondition(AppSettings(defaults: defaults).presentationMode == .notch)
        print("PASS: notch geometry, fallback and preference persistence")
        guard let layout = NotchLayout.current else {
            print("SKIP: no physical notch")
            return
        }
        let manager = NowPlayingManager(provider: IdleProvider())
        let focus = NSWorkspace.shared.frontmostApplication?.processIdentifier
        weak var released: NotchPanel?
        autoreleasepool {
            let panel = NotchPanel(layout: layout, manager: manager, settings: settings)
            released = panel
            panel.orderFrontRegardless()
            func settle(_ seconds: TimeInterval) {
                RunLoop.current.run(until: Date().addingTimeInterval(seconds))
            }
            @MainActor func hits(_ x: CGFloat, _ depth: CGFloat) -> Bool {
                let point = NSPoint(x: layout.camera.midX + x, y: layout.panel.maxY - depth)
                return NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: 0) == panel.windowNumber
            }
            settle(0.25)
            print("camera", layout.camera, "panel", panel.frame)
            precondition(panel.frame == layout.panel, "expected \(layout.panel), got \(panel.frame)")
            let wing = layout.camera.width / 2 + 20
            precondition(hits(-wing, 15) && hits(wing, 15), "wing unavailable")
            precondition(!hits(0, 90), "collapsed panel intercepts clicks")
            let click = NSEvent.mouseEvent(with: .leftMouseDown,
                location: NSPoint(x: layout.panel.width / 2 - wing, y: layout.panel.height - 15),
                modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: panel.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
            panel.sendEvent(click)
            settle(0.09)
            panel.sendEvent(click)
            settle(0.06)
            panel.sendEvent(click)
            settle(0.65)
            precondition(hits(0, 90) && !hits(222, 90), "expanded hit area")
            panel.sendEvent(click)
            settle(0.65)
            precondition(!hits(0, 90) && !panel.isKeyWindow)
            panel.orderOut(nil)
        }
        precondition(released == nil)
        precondition(focus == NSWorkspace.shared.frontmostApplication?.processIdentifier)
        let quality = AudioQualityManager(mediaManager: manager, settings: settings,
                                          provider: AppleMusicAccessibilityQualityProvider(),
                                          isAccessibilityTrusted: { false })
        let controller = StatusBarController(manager: manager, settings: settings,
                                             audioQualityManager: quality,
                                             launchAtLoginManager: LaunchAtLoginManager())
        withExtendedLifetime(controller) {
            for _ in 0..<3 {
                let panels = app.windows.compactMap { $0 as? NotchPanel }.filter { $0.isVisible }
                precondition(panels.count == 1)
                panels[0].setExpanded(true)
                settings.presentationMode = .toolbar
                precondition(!app.windows.contains { $0 is NotchPanel && $0.isVisible })
                settings.presentationMode = .notch
            }
            settings.presentationMode = .toolbar
        }
        print("PASS: repeated toolbar and notch transitions")
        print("PASS: notch window placement, hit regions, reversal, focus and release")
    }
}

@MainActor
private final class IdleProvider: MediaProvider {
    let identifier = "notch-test"
    var onMediaChanged: ((MediaInfo?) -> Void)?
    var onIssuesChanged: (([MediaSource: MediaIssue]) -> Void)?
    func startMonitoring() {}
    func stopMonitoring() {}
}
