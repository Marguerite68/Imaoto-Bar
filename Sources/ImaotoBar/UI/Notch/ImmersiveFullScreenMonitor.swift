import AppKit
import Combine

/// Watches while an immersive panel is requested. Window geometry also covers players
/// that fill a display without creating a native full-screen Space.
@MainActor
final class ImmersiveFullScreenMonitor {
    private let detect: () -> Bool
    private let onChange: (Bool) -> Void
    private let workspace: NotificationCenter
    private var observers = Set<AnyCancellable>()
    private(set) var isMonitoring = false
    private var fullScreen = false

    init(camera: CGRect, workspace: NotificationCenter = NSWorkspace.shared.notificationCenter,
         detect: (() -> Bool)? = nil, onChange: @escaping (Bool) -> Void) {
        self.workspace = workspace
        self.detect = detect ?? { Self.detectFullScreen(around: camera) }
        self.onChange = onChange
    }

    func start() {
        guard !isMonitoring else { refresh(); return }
        isMonitoring = true
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification,
                     NSWorkspace.didWakeNotification] {
            workspace.publisher(for: name).receive(on: DispatchQueue.main)
                .sink { [weak self] _ in self?.refresh() }.store(in: &observers)
        }
        for name in [NSApplication.didChangeScreenParametersNotification,
                     NSWindow.didEnterFullScreenNotification, NSWindow.didExitFullScreenNotification] {
            NotificationCenter.default.publisher(for: name).receive(on: DispatchQueue.main)
                .sink { [weak self] _ in self?.refresh() }.store(in: &observers)
        }
        // Borderless video full screen and resizing don't necessarily post a
        // workspace notification. No window titles or screen images are read.
        Timer.publish(every: 0.5, tolerance: 0.1, on: .main, in: .common).autoconnect()
            .sink { [weak self] _ in self?.refresh() }.store(in: &observers)
        refresh()
    }

    func stop() {
        isMonitoring = false
        observers.removeAll()
        fullScreen = false
    }

    private func refresh() {
        guard isMonitoring else { return }
        let next = detect()
        guard next != fullScreen else { return }
        fullScreen = next
        onChange(next)
    }

    static func windowCoversScreen(_ window: CGRect, screen: CGRect, topInset: CGFloat) -> Bool {
        // On notched Macs, native full-screen windows may stop below the camera
        // strip. A maximized desktop window still leaves the Dock or menu bar.
        let tolerance: CGFloat = 1
        return window.minX <= screen.minX + tolerance && window.maxX >= screen.maxX - tolerance &&
            window.minY <= screen.minY + topInset + 0.5 && window.maxY >= screen.maxY - tolerance
    }

    static func quartzFrame(_ frame: CGRect, primaryTop: CGFloat) -> CGRect {
        CGRect(x: frame.minX, y: primaryTop - frame.maxY, width: frame.width, height: frame.height)
    }

    static func topInset(screen: CGRect, cameraHeight: CGFloat, windows: [[String: Any]]) -> CGFloat {
        guard cameraHeight > 0 else { return 0 }
        // Native full screen may reserve the menu strip (37pt on the test Mac),
        // rather than just the camera's safe area (32pt). The desktop's maximized
        // windows begin below that strip, with an additional separator point.
        // Hidden full-screen menu bars can remain listed with zero alpha.
        return windows.reduce(cameraHeight) { inset, info in
            guard let layer = info[kCGWindowLayer as String] as? Int,
                  layer >= Int(CGWindowLevelForKey(.mainMenuWindow)),
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: bounds),
                  abs(rect.minX - screen.minX) <= 1, abs(rect.minY - screen.minY) <= 1,
                  abs(rect.width - screen.width) <= 1, rect.height <= cameraHeight * 1.5 else { return inset }
            return max(inset, rect.height)
        }
    }

    static func isFullScreenWindow(_ info: [String: Any], screen: CGRect, topInset: CGFloat) -> Bool {
        // System overlays can have display-sized bounds even on the desktop.
        // Include ordinary windows and floating players, rather than those layers.
        guard let layer = info[kCGWindowLayer as String] as? Int,
              layer == Int(CGWindowLevelForKey(.normalWindow)) || layer == Int(CGWindowLevelForKey(.floatingWindow)),
              (info[kCGWindowAlpha as String] as? Double ?? 1) > 0,
              let bounds = info[kCGWindowBounds as String] as? NSDictionary,
              let rect = CGRect(dictionaryRepresentation: bounds) else { return false }
        return windowCoversScreen(rect, screen: screen, topInset: topInset)
    }

    private static func detectFullScreen(around camera: CGRect) -> Bool {
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(camera) }),
              let primary = NSScreen.screens.first,
              let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                       kCGNullWindowID) as? [[String: Any]] else { return false }
        let frame = quartzFrame(screen.frame, primaryTop: primary.frame.maxY)
        let inset = topInset(screen: frame, cameraHeight: screen.safeAreaInsets.top, windows: windows)
        return windows.contains { info in
            isFullScreenWindow(info, screen: frame, topInset: inset)
        }
    }
}
