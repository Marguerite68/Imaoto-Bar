import SwiftUI

struct NotchArtworkMotion: AnimatableModifier {
    let compact: CGRect
    let expanded: CGRect
    var progress: CGFloat
    let reduceMotion: Bool

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let frame = Self.frame(compact: compact, expanded: expanded, progress: progress)
        let haze = reduceMotion ? 0 : Self.haze(progress)
        let corner = 4 + 6 * min(1, max(0, progress))
        content
            .scaleEffect(frame.width / 100)
            .frame(width: frame.width, height: frame.height)
            .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
            .blur(radius: 10 * haze)
            .opacity(1 - 0.25 * Double(haze))
            .position(x: frame.midX, y: frame.midY)
    }

    static func frame(compact: CGRect, expanded: CGRect, progress: CGFloat) -> CGRect {
        let p = min(1, max(0, progress))
        let travel = smooth(p)
        // Let the body open before growing the cover's sharp edges.
        let growth = smooth((p - 0.22) / 0.78)
        let side = compact.width + (expanded.width - compact.width) * growth
        let x = compact.midX + (expanded.midX - compact.midX) * travel
        let y = compact.midY + (expanded.midY - compact.midY) * travel
        return CGRect(x: x - side / 2, y: y - side / 2, width: side, height: side)
    }

    static func haze(_ progress: CGFloat) -> CGFloat {
        let p = min(1, max(0, progress))
        return smooth(p / 0.25) * smooth((1 - p) / 0.30)
    }

    private static func smooth(_ value: CGFloat) -> CGFloat {
        let t = min(1, max(0, value))
        return t * t * (3 - 2 * t)
    }
}
