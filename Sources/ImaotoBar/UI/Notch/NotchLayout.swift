import AppKit

struct NotchLayout: Equatable {
    let camera: CGRect
    let panel: CGRect
    var wing: CGFloat { compactHeight }

    // Overlap the lower camera edge by one point, without changing the
    // measured camera bounds or shifting the center of the two wings.
    var compactHeight: CGFloat { camera.height + 1 }
    var coverInset: CGFloat { min(5, compactHeight / 4) }
    static let hoverExpansion: CGFloat = 0.025
    private static let detailHeight: CGFloat = 144
    func compactCover(hovering: Bool) -> CGRect {
        let progress = hovering ? Self.hoverExpansion : 0
        let side = compactHeight + Self.detailHeight * progress - 2 * coverInset
        return CGRect(x: bodyInset(expansion: progress, presence: 1) + coverInset,
                      y: coverInset, width: side, height: side)
    }

    private func bodyInset(expansion: CGFloat, presence: CGFloat) -> CGFloat {
        let inset = (panel.width - camera.width) / 2 - wing * presence
        return inset + (expandedInset - inset) * expansion
    }

    private let expandedInset: CGFloat = 30
    private let detailsPadding: CGFloat = 22
    var expandedCover: CGRect {
        CGRect(x: expandedInset + detailsPadding, y: compactHeight + detailsPadding,
               width: 100, height: 100)
    }

    var metadata: CGRect {
        let start = expandedCover.maxX + 18
        return CGRect(x: start, y: expandedCover.midY - 60,
                      width: panel.width - expandedCover.minX - start, height: 120)
    }

    var expandedPanel: CGRect {
        // The fully extended shoulders end 18 points inside the drawing canvas.
        panel.insetBy(dx: 14, dy: 0)
    }

    var compactPanel: CGRect {
        camera.insetBy(dx: -(wing + 9), dy: 0)
            .union(camera.offsetBy(dx: 0, dy: -(compactHeight - camera.height + 4)))
    }

    @MainActor static var current: NotchLayout? {
        NSScreen.screens.lazy.compactMap { screen in
            NotchLayout(screen: screen.frame, top: screen.safeAreaInsets.top,
                        left: screen.auxiliaryTopLeftArea, right: screen.auxiliaryTopRightArea)
        }.first
    }

    init?(screen: CGRect, top: CGFloat, left: CGRect?, right: CGRect?) {
        guard top > 0, let left, let right, right.minX > left.maxX else { return nil }
        camera = CGRect(x: left.maxX, y: screen.maxY - top,
                        width: right.minX - left.maxX, height: top)
        // Reserve room for spring overshoot, including on offset displays.
        let width = camera.width + 2 * max(90, ceil((460 - camera.width) / 2))
        panel = CGRect(x: camera.midX - width / 2, y: camera.minY - 168,
                       width: width, height: top + 168)
        guard screen.contains(panel) else { return nil }
    }

    // Local coordinates start at the top. Each shoulder turns inward from the screen edge.
    func outline(expansion: CGFloat, presence: CGFloat = 1) -> CGPath {
        let t = max(0, expansion)
        let progress = max(0, presence)
        let x = bodyInset(expansion: t, presence: progress)
        let end = panel.width - x
        let h = camera.height + progress + Self.detailHeight * t
        let shoulder = min(6 * progress + 6 * t, h / 4)
        let radius = min(10 + 16 * t, h / 2)
        let path = CGMutablePath()
        path.move(to: CGPoint(x: x - shoulder, y: 0))
        path.addArc(tangent1End: CGPoint(x: x, y: 0), tangent2End: CGPoint(x: x, y: h), radius: shoulder)
        path.addArc(tangent1End: CGPoint(x: x, y: h), tangent2End: CGPoint(x: end, y: h), radius: radius)
        path.addArc(tangent1End: CGPoint(x: end, y: h), tangent2End: CGPoint(x: end, y: 0), radius: radius)
        path.addArc(tangent1End: CGPoint(x: end, y: 0), tangent2End: CGPoint(x: end + shoulder, y: 0), radius: shoulder)
        path.closeSubpath()
        return path
    }
}
