import AppKit
import Combine
import SwiftUI

@MainActor
final class NotchPanel: NSPanel {
    let layout: NotchLayout
    private let state = NotchState()
    private var spectrumObserver: AnyCancellable?
    private var stripObserver: AnyCancellable?
    private var canvasTop: NSLayoutConstraint?
    private var trim: Task<Void, Never>?
    private var transition: Task<Void, Never>?
    private(set) var isPresenting = false
    private(set) var isSuppressedForFullScreen = false
    private var fullScreenMonitor: ImmersiveFullScreenMonitor?
    private var outsideClick: Any?
    private var localClick: Any?
    private let manager: NowPlayingManager
    weak var favoriteArea: NSView?
    weak var infoButton: NotchInfoButton.Control?
    var onMenu: ((NSEvent, NSView) -> Void)?

    init(layout: NotchLayout, manager: NowPlayingManager, settings: AppSettings, quality: AudioQualityManager,
         spectrum: SpectrumSession, fullScreenCheck: (() -> Bool)? = nil) {
        self.layout = layout
        self.manager = manager
        super.init(contentRect: layout.panel, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isMovable = false
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenNone, .ignoresCycle]
        let host = NSHostingView(rootView: NotchContentView(layout: layout, state: state,
                                                     manager: manager, settings: settings, quality: quality,
                                                     meter: spectrum.meter))
        host.sizingOptions = []
        let container = NSView(frame: CGRect(origin: .zero, size: layout.panel.size))
        container.wantsLayer = true
        container.layer?.masksToBounds = true
        host.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(host)
        let top = host.topAnchor.constraint(equalTo: container.topAnchor)
        canvasTop = top
        NSLayoutConstraint.activate([
            host.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            top,
            host.widthAnchor.constraint(equalToConstant: layout.panel.width),
            host.heightAnchor.constraint(equalToConstant: layout.panel.height)
        ])
        let requestID = UUID()
        spectrumObserver = Publishers.CombineLatest3(
            manager.$mediaInfo, state.$present, state.$expanded
        )
        .map { media, present, expanded -> MediaSource? in
            guard present, !expanded, media?.playbackState == .playing else { return nil }
            return media?.application
        }
        .removeDuplicates()
        .sink { [weak spectrum] source in spectrum?.request(source, forPanel: requestID) }
        contentView = container
        setPanelFrame(layout.compactPanel)
        if layout.transparent {
            // @Published fires before storage changes. Resizing the window
            // synchronously can lay out the old width and consume the update.
            stripObserver = state.$titleWidth.dropFirst().removeDuplicates()
                .receive(on: DispatchQueue.main)
                .sink { [weak self] width in
                    guard let self, self.state.titleWidth == width, self.state.present,
                          !self.state.expanded, self.isPresenting else { return }
                    self.resizeStrip(titleWidth: width)
                }
        }
        fullScreenMonitor = ImmersiveFullScreenMonitor(camera: layout.camera, detect: fullScreenCheck) { [weak self] hidden in
            self?.setFullScreenSuppressed(hidden)
        }
    }

    private func resizeStrip(titleWidth: CGFloat) {
        trim?.cancel()
        let target = layout.stripPanel(titleWidth: titleWidth)
        if target.width >= frame.width && frame.height <= layout.compactHeight {
            setFrame(target, display: false)
        } else {
            trimAfterAnimation()
        }
    }

    // Animate in screen coordinates, then exclude the menu bar from the
    // actual window without shifting the artwork or controls on screen.
    private func setPanelFrame(_ target: CGRect) {
        if layout.transparent {
            canvasTop?.constant = target.maxY - layout.panel.maxY
        }
        setFrame(target, display: false)
        contentView?.layoutSubtreeIfNeeded()
    }

    private func trimAfterAnimation() {
        let delay = layout.transparent ? 560 : 460
        trim = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(delay))
            guard !Task.isCancelled, let self else { return }
            if self.state.expanded {
                self.setPanelFrame(self.layout.expandedPanel)
                return
            }
            let frame = self.layout.transparent ? self.layout.stripPanel(titleWidth: self.state.titleWidth)
                                                : self.layout.compactPanel
            self.setPanelFrame(frame)
        }
    }

    func present() {
        guard !isPresenting else { return }
        isPresenting = true
        fullScreenMonitor?.start()
        if !isSuppressedForFullScreen { show() }
    }

    private func show() {
        transition?.cancel()
        if layout.transparent && !state.expanded && !isVisible {
            setPanelFrame(layout.stripPanel(titleWidth: state.titleWidth))
        }
        ignoresMouseEvents = false
        if isVisible {
            state.present = true
            return
        }
        orderFrontRegardless()
        // Commit the zero-width wings before changing the SwiftUI animation target.
        contentView?.displayIfNeeded()
        transition = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(20))
            guard !Task.isCancelled else { return }
            self?.state.present = true
        }
    }

    func retract(completion: @escaping @MainActor () -> Void) {
        guard isPresenting else { return }
        transition?.cancel()
        isPresenting = false
        fullScreenMonitor?.stop()
        isSuppressedForFullScreen = false
        ignoresMouseEvents = true
        state.present = false
        setExpanded(false)
        transition = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(420))
            guard !Task.isCancelled, let self else { return }
            self.orderOut(nil)
            completion()
        }
    }

    func detach() {
        isPresenting = false
        fullScreenMonitor?.stop()
        isSuppressedForFullScreen = false
        infoButton?.dismiss()
        state.present = false
        stripObserver?.cancel()
        spectrumObserver?.cancel()
        transition?.cancel()
        trim?.cancel()
        removeMonitors()
        orderOut(nil)
    }

    private func setFullScreenSuppressed(_ suppressed: Bool) {
        guard isSuppressedForFullScreen != suppressed else { return }
        isSuppressedForFullScreen = suppressed
        guard isPresenting else { return }
        if suppressed {
            // Stop capture and dismiss any explanation immediately. In particular,
            // don't leave a shrinking overlay above the entering full-screen video.
            transition?.cancel()
            state.present = false
            setExpanded(false)
            infoButton?.dismiss()
            ignoresMouseEvents = true
            orderOut(nil)
            trim?.cancel()
            setPanelFrame(layout.compactPanel)
        } else {
            show()
        }
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown:
            if !state.expanded, event.modifierFlags.contains(.option), manager.mediaInfo?.isFavorite != nil {
                manager.toggleFavorite()
            } else if state.expanded, let area = favoriteArea, area.window === self,
                      area.bounds.contains(area.convert(event.locationInWindow, from: nil)) {
                manager.toggleFavorite()
            } else if state.expanded, let button = infoButton, button.window === self,
               button.bounds.contains(button.convert(event.locationInWindow, from: nil)) {
                button.toggleExplanation()
            } else {
                setExpanded(!state.expanded)
            }
        case .rightMouseDown:
            setExpanded(false)
            if let contentView { onMenu?(event, contentView) }
        default:
            super.sendEvent(event)
        }
    }

    func setExpanded(_ expanded: Bool) {
        guard state.expanded != expanded else { return }
        trim?.cancel()
        // Keep the hosted canvas anchored to the top while removing the
        // inactive rectangular window below the wings from hit testing.
        if layout.transparent {
            setPanelFrame(layout.expandedPanel.union(layout.compactPanel))
            if expanded { trimAfterAnimation() }
        } else if expanded {
            setFrame(layout.expandedPanel, display: false)
        }
        state.expanded = expanded
        if expanded {
            let mask: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown]
            outsideClick = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] _ in
                guard let self, self.screen?.frame.contains(NSEvent.mouseLocation) == true else { return }
                self.setExpanded(false)
            }
            localClick = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
                guard let self, event.window !== self,
                      event.window?.screen == self.screen else { return event }
                if let popover = self.infoButton?.popoverWindow, event.window === popover { return event }
                self.setExpanded(false)
                return event
            }
        } else {
            infoButton?.dismiss()
            removeMonitors()
            trimAfterAnimation()
        }
    }

    private func removeMonitors() {
        if let outsideClick { NSEvent.removeMonitor(outsideClick) }
        if let localClick { NSEvent.removeMonitor(localClick) }
        outsideClick = nil
        localClick = nil
    }

    deinit {
        if let outsideClick { NSEvent.removeMonitor(outsideClick) }
        if let localClick { NSEvent.removeMonitor(localClick) }
    }
}
