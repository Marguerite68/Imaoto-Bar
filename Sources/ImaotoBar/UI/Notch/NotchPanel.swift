import AppKit
import SwiftUI

@MainActor
final class NotchPanel: NSPanel {
    let layout: NotchLayout
    private let state = NotchState()
    private var outsideClick: Any?
    private var localClick: Any?
    var onMenu: ((NSEvent, NSView) -> Void)?

    init(layout: NotchLayout, manager: NowPlayingManager, settings: AppSettings) {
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
                                                     manager: manager, settings: settings))
        host.sizingOptions = []
        contentView = host
        setFrame(layout.panel, display: false)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown:
            setExpanded(!state.expanded)
        case .rightMouseDown:
            setExpanded(false)
            if let contentView { onMenu?(event, contentView) }
        default:
            super.sendEvent(event)
        }
    }

    func setExpanded(_ expanded: Bool) {
        guard state.expanded != expanded else { return }
        state.expanded = expanded
        if expanded {
            let mask: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown]
            outsideClick = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] _ in
                self?.setExpanded(false)
            }
            localClick = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
                if event.window !== self { self?.setExpanded(false) }
                return event
            }
        } else {
            removeMonitors()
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
    @Published var expanded = false
}

private struct NotchShape: Shape {
    let layout: NotchLayout
    var animatableData: CGFloat

    func path(in rect: CGRect) -> Path {
        Path(layout.outline(expansion: animatableData))
    }
}

private struct NotchView: View {
    let layout: NotchLayout
    @ObservedObject var state: NotchState
    @ObservedObject var manager: NowPlayingManager
    @ObservedObject var settings: AppSettings
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let media = manager.mediaInfo
        let expansion: CGFloat = state.expanded ? 1 : (hovering && !reduceMotion ? 0.025 : 0)
        let shape = NotchShape(layout: layout, animatableData: expansion)
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Image(systemName: media == nil ? "zzz" : "music.note")
                    .frame(width: layout.wing)
                Color.clear.frame(width: layout.camera.width)
                Image(systemName: state.expanded ? "chevron.up" : "chevron.down")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: layout.wing)
            }
            .frame(height: layout.camera.height)
            VStack(spacing: 7) {
                Text(media?.title ?? L10n.text(.noReadableMedia, language: settings.language))
                    .font(.system(size: 18, weight: .semibold))
                if let media {
                    Text([media.artist, media.album].compactMap { $0 }.joined(separator: " · "))
                        .foregroundStyle(.secondary)
                    Text(media.application.displayName + " · " + media.playbackState.displayName)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)
            .frame(width: 340, height: 136)
            .opacity(state.expanded ? 1 : 0)
            .offset(y: state.expanded || reduceMotion ? 0 : -18)
        }
        .frame(width: layout.panel.width, height: layout.panel.height, alignment: .top)
        .environment(\.colorScheme, .dark)
        .foregroundStyle(.white)
        .background(Color.black)
        .mask(shape)
        .contentShape(shape)
        .onHover { hovering = $0 }
        .animation(reduceMotion ? nil : .spring(response: 0.38, dampingFraction: 0.82),
                   value: expansion)
    }
}
