import AppKit
import Combine
import SwiftUI

@MainActor
final class DetailsPanelController: NSObject {
    private let manager: NowPlayingManager
    private let settings: AppSettings
    private let audioQualityManager: AudioQualityManager
    private var hostingView: NSView?
    private var contentSize: NSSize
    private let panel: NSPanel
    private var sizeCancellable: AnyCancellable?
    private var localMouseMonitor: Any?
    private var globalMouseMonitor: Any?
    private weak var statusButton: NSStatusBarButton?

    init(
        manager: NowPlayingManager,
        settings: AppSettings,
        audioQualityManager: AudioQualityManager
    ) {
        self.manager = manager
        self.settings = settings
        self.audioQualityManager = audioQualityManager
        contentSize = DetailsPanelLayout.contentSize(
            for: manager.mediaInfo,
            recognitionEnabled: settings.showsQualityDetails(for: manager.mediaInfo?.application)
        )
        panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: contentSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        super.init()

        let materialView = NSVisualEffectView(frame: NSRect(origin: .zero, size: contentSize))
        materialView.material = .popover
        materialView.blendingMode = .behindWindow
        materialView.state = .active
        materialView.wantsLayer = true
        materialView.layer?.cornerRadius = DetailsPanelLayout.panelRadius(for: contentSize)
        materialView.layer?.cornerCurve = .continuous
        materialView.layer?.masksToBounds = true

        panel.contentView = materialView
        panel.isReleasedWhenClosed = false
        panel.isFloatingPanel = true
        panel.becomesKeyOnlyIfNeeded = true
        panel.hidesOnDeactivate = false
        panel.backgroundColor = .clear
        panel.isOpaque = false
        // The system shadow follows the rectangular panel frame, not the
        // rounded material mask, so it creates a visible square outline.
        panel.hasShadow = false
        panel.level = .popUpMenu
        panel.collectionBehavior = [.transient, .stationary, .fullScreenAuxiliary]

    }

    private func attachContent() {
        guard hostingView == nil, let materialView = panel.contentView else { return }
        let hostingView = NSHostingView(
            rootView: NowPlayingDetailsView(
                manager: manager,
                settings: settings,
                audioQualityManager: audioQualityManager
            )
        )
        hostingView.frame = materialView.bounds
        hostingView.autoresizingMask = [.width, .height]
        materialView.addSubview(hostingView)
        self.hostingView = hostingView
        sizeCancellable = Publishers.CombineLatest4(
            manager.$mediaInfo,
            settings.$audioQualityRecognitionEnabled,
            settings.$language,
            settings.$hideUnsupportedQualityDetails
        )
        .map { mediaInfo, recognitionEnabled, _, hideUnsupported in
            DetailsPanelLayout.contentSize(
                for: mediaInfo,
                recognitionEnabled: recognitionEnabled && !(hideUnsupported && mediaInfo?.application != .appleMusic)
            )
        }
        .removeDuplicates()
        .sink { [weak self] size in
            self?.updateContentSize(size)
        }
    }

    private func updateContentSize(_ size: NSSize) {
        guard contentSize != size else { return }
        let previousSize = contentSize
        contentSize = size
        panel.contentView?.layer?.cornerRadius = DetailsPanelLayout.panelRadius(for: size)
        var frame = panel.frame
        frame.origin.x -= (size.width - previousSize.width) / 2
        frame.origin.y -= size.height - previousSize.height
        frame.size = size
        if let visibleFrame = panel.screen?.visibleFrame ?? NSScreen.main?.visibleFrame {
            frame.origin.x = min(
                max(frame.origin.x, visibleFrame.minX),
                visibleFrame.maxX - size.width
            )
            frame.origin.y = min(
                max(frame.origin.y, visibleFrame.minY),
                visibleFrame.maxY - size.height
            )
        }
        panel.setFrame(frame, display: panel.isVisible, animate: panel.isVisible)
        panel.contentView?.frame = NSRect(origin: .zero, size: contentSize)
    }

    var isShown: Bool {
        panel.isVisible
    }

    func toggle(relativeTo button: NSStatusBarButton) {
        if isShown {
            close()
        } else {
            show(relativeTo: button)
        }
    }

    func close() {
        panel.orderOut(nil)
        statusButton = nil
        sizeCancellable = nil
        hostingView?.removeFromSuperview()
        hostingView = nil
        removeMouseMonitors()
    }

    private func show(relativeTo button: NSStatusBarButton) {
        guard let statusBarWindow = button.window,
              let fallbackScreen = statusBarWindow.screen ?? NSScreen.main else {
            return
        }

        statusButton = button
        attachContent()
        let buttonFrameInWindow = button.convert(button.bounds, to: nil)
        let buttonFrame = statusBarWindow.convertToScreen(buttonFrameInWindow)

        let openingScreenFrame = DetailsPanelPlacement.screenFrame(
            containing: buttonFrame,
            availableScreens: NSScreen.screens.map(\.frame),
            fallback: fallbackScreen.frame
        )
        let openingScreen = NSScreen.screens.first(where: { $0.frame == openingScreenFrame }) ?? fallbackScreen
        let frame = DetailsPanelPlacement.panelFrame(
            buttonFrame: buttonFrame,
            screenVisibleFrame: openingScreen.visibleFrame,
            contentSize: contentSize
        )

        panel.setFrame(frame, display: true)
        installMouseMonitors()
        panel.orderFrontRegardless()
    }

    private func installMouseMonitors() {
        removeMouseMonitors()

        let mouseEvents: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        localMouseMonitor = NSEvent.addLocalMonitorForEvents(matching: mouseEvents) { [weak self] event in
            let clickLocation = NSEvent.mouseLocation
            Task { @MainActor [weak self] in
                self?.dismissIfClickIsOutsidePanel(at: clickLocation)
            }
            return event
        }
        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: mouseEvents) { [weak self] _ in
            let clickLocation = NSEvent.mouseLocation
            Task { @MainActor [weak self] in
                self?.dismissIfClickIsOutsidePanel(at: clickLocation)
            }
        }
    }

    private func dismissIfClickIsOutsidePanel(at clickLocation: NSPoint) {
        // The status button toggles on mouse-up. Keep its mouse-down from
        // closing the panel first, which would make that toggle reopen it.
        let buttonFrame = statusButton.flatMap { button in
            button.window?.convertToScreen(button.convert(button.bounds, to: nil))
        }
        guard isShown,
              DetailsPanelPlacement.shouldDismiss(
                panelFrame: panel.frame,
                statusButtonFrame: buttonFrame,
                forClickAt: clickLocation
              ) else {
            return
        }

        close()
    }

    private func removeMouseMonitors() {
        if let localMouseMonitor {
            NSEvent.removeMonitor(localMouseMonitor)
            self.localMouseMonitor = nil
        }
        if let globalMouseMonitor {
            NSEvent.removeMonitor(globalMouseMonitor)
            self.globalMouseMonitor = nil
        }
    }
}
