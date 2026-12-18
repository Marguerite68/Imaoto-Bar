import AppKit
import Combine
import SwiftUI

@MainActor
final class NotchPanel: NSPanel {
    let layout: NotchLayout
    private let state = NotchState()
    private var spectrumObserver: AnyCancellable?
    private var trim: Task<Void, Never>?
    private var transition: Task<Void, Never>?
    private(set) var isPresenting = false
    private var outsideClick: Any?
    private var localClick: Any?
    weak var infoButton: NotchInfoButton.Control?
    var onMenu: ((NSEvent, NSView) -> Void)?

    init(layout: NotchLayout, manager: NowPlayingManager, settings: AppSettings, quality: AudioQualityManager,
         spectrum: SpectrumSession) {
        self.layout = layout
        super.init(contentRect: layout.panel, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isMovable = false
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        let host = NSHostingView(rootView: NotchView(layout: layout, state: state,
                                                     manager: manager, settings: settings, quality: quality,
                                                     meter: spectrum.meter))
        host.sizingOptions = []
        let container = NSView(frame: CGRect(origin: .zero, size: layout.panel.size))
        container.wantsLayer = true
        container.layer?.masksToBounds = true
        host.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(host)
        NSLayoutConstraint.activate([
            host.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            host.topAnchor.constraint(equalTo: container.topAnchor),
            host.widthAnchor.constraint(equalToConstant: layout.panel.width),
            host.heightAnchor.constraint(equalToConstant: layout.panel.height)
        ])
        spectrumObserver = Publishers.CombineLatest3(
            manager.$mediaInfo, state.$present, state.$expanded
        )
        .map { media, present, expanded -> MediaSource? in
            guard present, !expanded, media?.playbackState == .playing else { return nil }
            return media?.application
        }
        .removeDuplicates()
        .sink { [weak spectrum] source in spectrum?.select(source) }
        contentView = container
        setFrame(layout.compactPanel, display: false)
    }

    func present() {
        guard !isPresenting else { return }
        transition?.cancel()
        isPresenting = true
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
        infoButton?.dismiss()
        state.present = false
        spectrumObserver?.cancel()
        transition?.cancel()
        trim?.cancel()
        removeMonitors()
        orderOut(nil)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown:
            if state.expanded, let button = infoButton, button.window === self,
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
        if expanded { setFrame(layout.expandedPanel, display: false) }
        state.expanded = expanded
        if expanded {
            let mask: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown]
            outsideClick = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] _ in
                self?.setExpanded(false)
            }
            localClick = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
                guard let self, event.window !== self else { return event }
                if let popover = self.infoButton?.popoverWindow, event.window === popover { return event }
                self.setExpanded(false)
                return event
            }
        } else {
            infoButton?.dismiss()
            removeMonitors()
            trim = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(500))
                guard !Task.isCancelled, let self else { return }
                self.setFrame(self.layout.compactPanel, display: false)
            }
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

private final class NotchState: ObservableObject {
    @Published var present = false
    @Published var expanded = false
}

private struct NotchShape: Shape {
    let layout: NotchLayout
    var animatableData: AnimatablePair<CGFloat, CGFloat>

    func path(in rect: CGRect) -> Path {
        Path(layout.outline(expansion: animatableData.first, presence: animatableData.second))
    }
}

private struct NotchView: View {
    let layout: NotchLayout
    @ObservedObject var state: NotchState
    @ObservedObject var manager: NowPlayingManager
    @ObservedObject var settings: AppSettings
    @ObservedObject var quality: AudioQualityManager
    let meter: SpectrumMeter
    @State private var lastTrack: MediaInfo?
    @State private var tint = ArtworkTint.neutral
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let media = manager.mediaInfo ?? lastTrack
        let visible = state.present
        let preview = visible && hovering && !reduceMotion && !state.expanded
        let expansion: CGFloat = state.expanded ? 1 : (preview ? NotchLayout.hoverExpansion : 0)
        let presence: CGFloat = visible || reduceMotion ? 1 : 0
        let shape = NotchShape(layout: layout, animatableData: .init(expansion, presence))
        let compact = layout.compactCover(hovering: preview)
        let cover = state.expanded ? layout.expandedCover : compact
        let slide = (1 - presence) * layout.wing / 2
        let rightCenter = layout.panel.width - compact.midX - slide

        ZStack(alignment: .topLeading) {
            if let media {
                if !state.expanded {
                    Group {
                        if media.playbackState == .paused {
                            Image(systemName: "pause.fill")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.secondary)
                        } else {
                            SpectrumBars(meter: meter, tint: tint)
                        }
                    }
                    .position(x: rightCenter, y: compact.midY)
                    .transition(.opacity)
                }

                NotchMetadata(language: settings.language, media: media, recognitionEnabled: settings.audioQualityRecognitionEnabled,
                              quality: quality.quality, unavailableReason: quality.unavailableReason)
                    .frame(width: layout.metadata.width, height: layout.metadata.height, alignment: .leading)
                    .position(x: layout.metadata.midX, y: layout.metadata.midY)
                    .opacity(state.expanded ? 1 : 0)
                    .offset(y: state.expanded || reduceMotion ? 0 : -14)
                    .accessibilityHidden(!state.expanded)

                // Keep the same artwork task and image alive through both directions.
                ZStack {
                    AlbumArtworkView(mediaInfo: media, size: cover.width, cornerRadius: state.expanded ? 10 : 4,
                                     onTint: { tint = $0 })
                        .id(media.id)
                        .transition(.opacity)
                }
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: media.id)
                .position(x: cover.midX + slide, y: cover.midY)
            }
        }
        .frame(width: layout.panel.width, height: layout.panel.height, alignment: .topLeading)
        .opacity(visible ? 1 : 0)
        .environment(\.colorScheme, .dark)
        .foregroundStyle(.white)
        .background(Color.black)
        .mask(shape)
        .opacity(reduceMotion && !visible ? 0 : 1)
        .onAppear { lastTrack = manager.mediaInfo }
        .onChange(of: manager.mediaInfo) { _, info in if let track = info { lastTrack = track } }
        .contentShape(shape)
        .onHover { hovering = $0 }
        .animation(reduceMotion ? nil : .spring(response: 0.38, dampingFraction: 0.82),
                   value: expansion)
        .animation(reduceMotion ? .easeInOut(duration: 0.16) :
                    .timingCurve(0.22, 0.78, 0.22, 1, duration: 0.38), value: visible)
    }
}
