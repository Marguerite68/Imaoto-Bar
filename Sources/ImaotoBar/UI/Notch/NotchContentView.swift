import SwiftUI

final class NotchState: ObservableObject {
    @Published var present = false
    @Published var expanded = false

    init(present: Bool = false) { self.present = present }
}

struct NotchShape: Shape {
    let layout: NotchLayout
    var animatableData: AnimatablePair<CGFloat, CGFloat>

    func path(in rect: CGRect) -> Path {
        Path(layout.outline(expansion: animatableData.first, presence: animatableData.second))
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
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let media = manager.mediaInfo ?? (sampleMedia ?? lastTrack)
        let visible = state.present
        let preview = visible && hovering && !reduceMotion && !state.expanded
        let expansion: CGFloat = state.expanded ? 1 : (preview ? NotchLayout.hoverExpansion : 0)
        let presence: CGFloat = visible || reduceMotion ? 1 : 0
        let shape = NotchShape(layout: layout, animatableData: .init(expansion, presence))
        let compact = layout.compactCover(hovering: preview)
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
                    AlbumArtworkView(mediaInfo: media, size: 100, cornerRadius: 0,
                                     onTint: { tint = $0 })
                        .id(media.id)
                        .transition(.opacity)
                }
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: media.id)
                .modifier(NotchArtworkMotion(compact: compact.offsetBy(dx: slide, dy: 0),
                                             expanded: layout.expandedCover.offsetBy(dx: slide, dy: 0),
                                             progress: state.expanded ? 1 : 0, reduceMotion: reduceMotion))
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
