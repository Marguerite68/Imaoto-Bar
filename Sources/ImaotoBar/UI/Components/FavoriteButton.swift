import SwiftUI

extension NSColor {
    static let musicBlue = NSColor(displayP3Red: 76/255, green: 162/255, blue: 248/255, alpha: 1)
}

struct FavoriteButton: View {
    @ObservedObject var manager: NowPlayingManager
    let language: AppLanguage
    var inNotch = false
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let selected = manager.mediaInfo?.isFavorite {
            let failed = manager.favoriteFeedback == "exclamationmark.circle"
            let label = L10n.text(failed ? .favoriteFailed : (selected ? .unfavorite : .favorite), language: language)
            Button {
                manager.toggleFavorite()
            } label: {
                Image(systemName: failed ? "exclamationmark.circle" : (selected ? "star.fill" : "star"))
                    .font(.system(size: inNotch ? 16 : 14, weight: .medium))
                    .foregroundStyle(inNotch ? Color.white : Color(nsColor: .musicBlue))
                    .keyframeAnimator(initialValue: CGFloat(1), trigger: reduceMotion ? 0 : manager.favoritePulse) { view, scale in
                        view.scaleEffect(scale)
                    } keyframes: { _ in
                        CubicKeyframe(1.25, duration: 0.12)
                        CubicKeyframe(1, duration: 0.18)
                    }
                    .frame(width: 24, height: 24)
                    .background(.primary.opacity(hovering ? 0.09 : 0), in: Circle())
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(label)
            .help(label)
            .onHover { hovering = $0 }
            .background { if inNotch { FavoriteHitArea() } }
        }
    }
}

// The panel intercepts mouse-down to collapse. Register the actual SwiftUI button bounds.
private struct FavoriteHitArea: NSViewRepresentable {
    final class Marker: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            (window as? NotchPanel)?.favoriteArea = self
        }
    }
    func makeNSView(context: Context) -> Marker { Marker() }
    func updateNSView(_ view: Marker, context: Context) {}
}
