import SwiftUI

struct TrackHeading: View {
    @ObservedObject var manager: NowPlayingManager
    let media: MediaInfo
    let language: AppLanguage
    let inNotch: Bool
    let active: Bool
    let speed: Double
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 6) {
            GeometryReader { geometry in
                let title = HeadingLine(media.title, font: .systemFont(ofSize: inNotch ? 17 : 13, weight: .semibold))
                let artist = HeadingLine(media.artist ?? L10n.text(.unknownArtist, language: language),
                                         font: .systemFont(ofSize: inNotch ? 14 : 13, weight: inNotch ? .medium : .regular))
                let plan = TrackScrollPlan(titleWidth: title.width, artistWidth: artist.width,
                                           viewport: geometry.size.width, speed: speed)
                let moving = active && !reduceMotion && plan.duration > 0
                Group {
                    if moving {
                        KeyframeAnimator(initialValue: 0.0, repeating: true) { elapsed in
                            lines(title, artist, plan: plan, elapsed: elapsed)
                        } keyframes: { _ in
                            LinearKeyframe(0.0, duration: TrackScrollPlan.hold)
                            LinearKeyframe(plan.duration, duration: plan.duration)
                        }
                        .id(media.id)
                        .id(plan)
                    } else {
                        lines(title, artist, plan: plan, elapsed: 0)
                    }
                }
                .frame(width: geometry.size.width, height: geometry.size.height, alignment: .leading)
            }
            .frame(height: inNotch ? 44 : 38)
            FavoriteButton(manager: manager, language: language, inNotch: inNotch)
                .frame(width: 24, height: 24)
        }
    }

    private func lines(_ title: HeadingLine, _ artist: HeadingLine, plan: TrackScrollPlan,
                       elapsed: TimeInterval) -> some View {
        VStack(alignment: .leading, spacing: inNotch ? 4 : 6) {
            title.row(distance: plan.titleDistance, offset: plan.offset(distance: plan.titleDistance, elapsed: elapsed))
                .frame(height: inNotch ? 22 : 16)
            artist.row(distance: plan.artistDistance, offset: plan.offset(distance: plan.artistDistance, elapsed: elapsed))
                .frame(height: inNotch ? 18 : 16)
                // A masked secondary style loses the popover's vibrancy and becomes mid-gray.
                .foregroundStyle(inNotch || colorScheme == .dark ? Color.white.opacity(0.86) : Color.black.opacity(0.72))
        }
    }
}

private struct HeadingLine {
    let text: String
    let font: NSFont
    let width: CGFloat

    init(_ value: String, font: NSFont) {
        text = value.components(separatedBy: .newlines).joined(separator: " ")
        self.font = font
        width = TextMeasurer.width(of: text, font: font)
    }

    private var label: some View {
        Text(verbatim: text).font(Font(font)).lineLimit(1).fixedSize()
    }

    @ViewBuilder func row(distance: CGFloat, offset: CGFloat) -> some View {
        if distance > 0 {
            // Extend the mask into the artwork gap. At rest the first glyph is fully opaque.
            HStack(spacing: TrackScrollPlan.gap) {
                label.frame(width: width, alignment: .leading)
                label.accessibilityHidden(true)
            }
            .fixedSize()
            .offset(x: 12 - offset)
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            .mask {
                HStack(spacing: 0) {
                    LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing).frame(width: 12)
                    Color.black
                    LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: 20)
                }
            }
            .padding(.leading, -12)
        } else {
            label.frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        }
    }
}
