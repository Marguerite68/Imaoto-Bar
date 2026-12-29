import SwiftUI

final class NotchState: ObservableObject {
    @Published var present = false {
        didSet { if !present { clearTitle() } }
    }
    @Published private(set) var titleWidth: CGFloat = 0
    @Published var expanded = false {
        didSet { if expanded { clearTitle() } }
    }
    private var dismissal: Task<Void, Never>?

    @MainActor func announce(_ title: String) {
        guard present, !expanded else { return }
        dismissal?.cancel()
        titleWidth = NotchLayout.titleWidth(title)
        dismissal = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { self?.clearTitle() }
        }
    }

    func clearTitle() {
        dismissal?.cancel()
        dismissal = nil
        if titleWidth != 0 { titleWidth = 0 }
    }

    deinit { dismissal?.cancel() }

    init(present: Bool = false) { self.present = present }
}

struct NotchShape: Shape {
    let layout: NotchLayout
    var animatableData: AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>>

    func path(in rect: CGRect) -> Path {
        let (value, hover) = (animatableData.second.first, animatableData.second.second)
        if layout.transparent {
            return Path(layout.capsulePath(expansion: animatableData.first, width: value, hover: hover))
        }
        return Path(layout.outline(expansion: animatableData.first, presence: value))
    }
}

// A track change can interrupt either the reveal or the timed dismissal.
// Merge from the last rendered position, discarding the old target and velocity.
private struct TitleMotion: CustomAnimation {
    private enum Origin<V: VectorArithmetic>: AnimationStateKey {
        static var defaultValue: (time: TimeInterval, offset: V) { (0, .zero) }
    }

    func animate<V: VectorArithmetic>(value: V, time: TimeInterval,
                                      context: inout AnimationContext<V>) -> V? {
        let origin = context.state[Origin<V>.self]
        let t = max(0, (time - origin.time) / 0.45)
        guard t < 1 else { return nil }
        var delta = value - origin.offset
        delta.scale(by: t * t * (3 - 2 * t))
        return origin.offset + delta
    }

    func shouldMerge<V: VectorArithmetic>(previous: Animation, value: V, time: TimeInterval,
                                          context: inout AnimationContext<V>) -> Bool {
        guard let current = animate(value: value, time: time, context: &context) else { return false }
        context.state[Origin<V>.self] = (time, current)
        return true
    }
}

// Keep the title at its measured size throughout both directions. Animate
// only its visible area so a zero target width cannot discard the glyphs.
private struct TitleReveal: View, Animatable {
    var animatableData: CGFloat
    let fullWidth: CGFloat

    var body: some View {
        let width = min(fullWidth, max(0, animatableData))
        let progress = width / max(1, fullWidth)
        let feather = min(width / 2, 8 * (1 - progress))
        LinearGradient(stops: [
            .init(color: .clear, location: 0),
            .init(color: .white, location: feather / max(1, width)),
            .init(color: .white, location: 1 - feather / max(1, width)),
            .init(color: .clear, location: 1)
        ], startPoint: .leading, endPoint: .trailing)
        .frame(width: width)
        .opacity(min(1, progress * 2))
    }
}

// Shared by the screen panel and settings. Keep the original observable state
// and rendering lifecycle together so presentation and animations stay aligned.
struct NotchContentView: View {
    let layout: NotchLayout
    @ObservedObject var state: NotchState
    @ObservedObject var manager: NowPlayingManager
    @ObservedObject var settings: AppSettings
    @ObservedObject var quality: AudioQualityManager
    let meter: SpectrumMeter
    var sampleMedia: MediaInfo? = nil
    @State private var lastTrack: MediaInfo?
    @State private var tint = ArtworkTint.neutral
    @State private var titleImage: NSImage?
    @State private var hovering = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let media = manager.mediaInfo ?? (sampleMedia ?? lastTrack)
        let visible = state.present
        let preview = !layout.transparent && visible && hovering && !reduceMotion && !state.expanded
        let expansion: CGFloat = state.expanded ? 1 : (preview ? NotchLayout.hoverExpansion : 0)
        let presence: CGFloat = visible || reduceMotion ? 1 : 0
        let width = state.titleWidth
        let strip = layout.stripPanel(titleWidth: width)
        let hover = layout.transparent && visible && hovering && !reduceMotion && !state.expanded
        let shape = NotchShape(layout: layout, animatableData: .init(
            expansion, .init(layout.transparent ? strip.width : presence, hover ? 1 : 0)))
        let compact = layout.compactCover(hovering: preview, titleWidth: width)
        let slide = layout.transparent ? 0 : (1 - presence) * layout.wing / 2
        let rightCenter = layout.transparent ? (layout.panel.width + strip.width) / 2 - 18.5
                                             : layout.panel.width - compact.midX - slide

        ZStack(alignment: .topLeading) {
            if let media {
                if layout.transparent {
                    ZStack {
                        if let titleImage {
                            Image(nsImage: titleImage)
                                .renderingMode(.template)
                                .foregroundStyle(Color(nsColor: .labelColor))
                                .fixedSize()
                                .transition(.identity)
                        }
                    }
                    .frame(width: NotchLayout.maxTitleWidth, height: 17)
                    .mask {
                        TitleReveal(animatableData: width, fullWidth: titleImage?.size.width ?? 0)
                    }
                    .accessibilityLabel(media.title)
                    .accessibilityHidden(width == 0)
                    .position(x: layout.panel.width / 2, y: layout.compactHeight / 2)
                }
                if !state.expanded {
                    Group {
                        if media.playbackState == .paused {
                            Image(systemName: "pause.fill")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.secondary)
                        } else {
                            SpectrumBars(meter: meter, tint: tint, transparent: layout.transparent)
                        }
                    }
                    .opacity(manager.favoriteFeedback == nil ? 1 : 0)
                    .overlay {
                        if let symbol = manager.favoriteFeedback {
                            Image(systemName: symbol)
                                .font(.system(size: 15, weight: .medium))
                                .transition(.opacity)
                        }
                    }
                    .animation(.easeInOut(duration: 0.2), value: manager.favoriteFeedback != nil)
                    .position(x: rightCenter, y: layout.transparent ? floor(layout.compactHeight / 2) : compact.midY)
                    .transition(.opacity)
                }

                NotchMetadata(manager: manager, active: visible && state.expanded,
                              speed: settings.immersiveScrollingSpeed, language: settings.language,
                              media: media, settings: settings,
                              quality: quality.quality, unavailableReason: quality.unavailableReason)
                    .environment(\.colorScheme, .dark)
                    .foregroundStyle(.white)
                    .frame(width: layout.metadata.width, height: layout.metadata.height, alignment: .leading)
                    .position(x: layout.metadata.midX, y: layout.metadata.midY)
                    .opacity(state.expanded ? 1 : 0)
                    .offset(y: state.expanded || reduceMotion ? 0 : -14)
                    .accessibilityHidden(!state.expanded)

                // Keep the same artwork task and image alive through both directions.
                NotchArtworkMotion(media: media, tint: $tint,
                                   compact: compact.offsetBy(dx: slide, dy: 0),
                                   expanded: layout.expandedCover.offsetBy(dx: slide, dy: 0),
                                   progress: state.expanded ? 1 : 0, reduceMotion: reduceMotion,
                                   fitArtwork: layout.transparent)
                    .scaleEffect(hover ? 1.06 : 1, anchor: UnitPoint(x: compact.midX / layout.panel.width,
                                                                  y: compact.midY / layout.panel.height))
            }
        }
        .frame(width: layout.panel.width, height: layout.panel.height, alignment: .topLeading)
        .opacity(visible ? 1 : 0)
        .environment(\.colorScheme, layout.transparent ? scheme : .dark)
        .foregroundStyle(layout.transparent ? Color.primary : Color.white)
        .background {
            if layout.transparent {
                // Keep the entire menu strip clear, including during the morph.
                Color.black.opacity(state.expanded ? 1 : 0)
                    .padding(.top, layout.compactHeight)
            } else {
                Color.black
            }
        }
        .mask(shape)
        .opacity(reduceMotion && !visible ? 0 : 1)
        .onAppear { lastTrack = manager.mediaInfo }
        .onChange(of: manager.mediaInfo) { _, info in
            guard let track = info else { return }
            defer { lastTrack = track }
            guard layout.transparent, visible, !state.expanded, settings.announceTrack,
                  let previous = lastTrack, previous.id != track.id || previous.application != track.application
            else { return }
            titleImage = MenuBarTemplateImageRenderer.textImage(
                text: track.title, font: NotchLayout.titleFont, height: 17,
                maximumWidth: NotchLayout.maxTitleWidth)
            state.announce(track.title)
        }
        .onChange(of: visible) { _, active in
            if !active { hovering = false }
        }
        .onChange(of: settings.announceTrack) { _, enabled in
            if !enabled { state.clearTitle() }
        }
        .onDisappear { state.clearTitle() }
        .contentShape(shape)
        .onHover { hovering = $0 }
        .animation(reduceMotion ? nil : .spring(response: 0.38, dampingFraction: 0.82), value: hover)
        .animation(reduceMotion ? nil : Animation(TitleMotion()), value: width)
        .animation(reduceMotion ? nil : .spring(response: layout.transparent ? 0.50 : 0.38,
                                                 dampingFraction: layout.transparent ? 0.92 : 0.82),
                   value: expansion)
        .animation(reduceMotion ? .easeInOut(duration: 0.16) :
                    .timingCurve(0.22, 0.78, 0.22, 1, duration: 0.38), value: visible)
    }
}
