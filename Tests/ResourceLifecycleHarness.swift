import AppKit

@main @MainActor
struct ResourceLifecycleHarness {
    static func main() async {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let settings = AppSettings(transientDisplayMode: .title)
        let manager = NowPlayingManager(provider: EmptyMediaProvider())
        let quality = AudioQualityManager(mediaManager: manager, settings: settings,
                                          provider: EmptyQualityProvider(), isAccessibilityTrusted: { false })
        let item = NSStatusBar.system.statusItem(withLength: 24)
        defer { NSStatusBar.system.removeStatusItem(item) }
        guard let button = item.button, button.window != nil else { fatalError("status button unavailable") }
        let existing = Set(app.windows.map { ObjectIdentifier($0) })
        weak var released: DetailsPanelController?
        autoreleasepool {
            let controller = DetailsPanelController(manager: manager, settings: settings, audioQualityManager: quality)
            released = controller
            guard let panel = app.windows.first(where: { !existing.contains(ObjectIdentifier($0)) }) as? NSPanel else {
                fatalError("details panel unavailable")
            }
            precondition(panel.contentView?.subviews.isEmpty == true)
            for _ in 0..<5 {
                controller.toggle(relativeTo: button)
                precondition(controller.isShown && panel.contentView?.subviews.count == 1)
                controller.close()
                precondition(!controller.isShown && panel.contentView?.subviews.isEmpty == true)
            }
        }
        precondition(released == nil, "details controller retained after closing")
        await quality.stopMonitoring()
        manager.stopMonitoring()
        print("PASS: repeated details open/close releases hosting content and controller")
    }
}

@MainActor
private final class EmptyMediaProvider: MediaProvider {
    let identifier = "empty-test"
    var onMediaChanged: ((MediaInfo?) -> Void)?
    var onIssuesChanged: (([MediaSource: MediaIssue]) -> Void)?
    func startMonitoring() {}
    func stopMonitoring() {}
}

private actor EmptyQualityProvider: AudioQualityProvider {
    let identifier = "empty-quality"
    func currentQuality(for mediaInfo: MediaInfo) async -> AudioQualityProviderResult {
        .unavailable(.noCurrentMedia)
    }
}
