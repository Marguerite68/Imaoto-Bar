import AppKit

struct NotchLayout: Equatable {
    let transparent: Bool
    static let maxStripWidth: CGFloat = 220
    static let titleFont = NSFont.systemFont(ofSize: 13, weight: .medium)
    private static let stripWidth: CGFloat = 64
    static let maxTitleWidth = maxStripWidth - stripWidth - 8

    static func titleWidth(_ title: String) -> CGFloat {
        let measured = (title as NSString).size(withAttributes: [.font: titleFont]).width
        return min(maxTitleWidth, ceil(measured / 2) * 2)
    }
    let camera: CGRect
    let panel: CGRect
    var wing: CGFloat { compactHeight }

    // Overlap the lower camera edge by one point, without changing the
    // measured camera bounds or shifting the center of the two wings.
    var compactHeight: CGFloat { camera.height + (transparent ? 0 : 1) }
    var coverInset: CGFloat { transparent ? 3 : min(5, compactHeight / 4) }
    static let hoverExpansion: CGFloat = 0.025
    private static let detailHeight: CGFloat = 144
    func compactCover(hovering: Bool, titleWidth: CGFloat = 0) -> CGRect {
        if transparent {
            let side = min(18, compactHeight - 6)
            let left = (panel.width - stripPanel(titleWidth: titleWidth).width) / 2
            return CGRect(x: left + 10, y: floor((compactHeight - side) / 2), width: side, height: side)
        }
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
        if transparent {
            return CGRect(x: panel.minX + expandedInset, y: camera.minY - Self.detailHeight,
                          width: panel.width - 2 * expandedInset, height: Self.detailHeight)
        }
        return panel.insetBy(dx: 14, dy: 0)
    }

    var compactPanel: CGRect {
        if transparent { return stripPanel(titleWidth: 0) }
        return camera.insetBy(dx: -(wing + 9), dy: 0)
            .union(camera.offsetBy(dx: 0, dy: -(compactHeight - camera.height + 4)))
    }

    func stripPanel(titleWidth: CGFloat) -> CGRect {
        let extra = titleWidth > 0 ? min(titleWidth, Self.maxTitleWidth) + 8 : 0
        let width = Self.stripWidth + extra
        return CGRect(x: panel.midX - width / 2, y: camera.minY, width: width, height: compactHeight)
    }

    // Interpolate one outline, keeping the top edge inside the display at all times.
    func capsulePath(expansion: CGFloat, width: CGFloat, hover: CGFloat) -> CGPath {
        let t = min(1, max(0, expansion))
        let inset = (1 - t) * (1 - hover)
        let w = width + (expandedPanel.width - width) * t
        let h = compactHeight + (expandedPanel.height - compactHeight) * t - 2 * inset
        let rect = CGRect(x: (panel.width - w) / 2, y: inset + compactHeight * t, width: w, height: h)
        let radius = (compactHeight / 2 - inset) * (1 - t) + 24 * t
        return CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
    }

    init?(transparentScreen screen: CGRect, menuHeight: CGFloat) {
        transparent = true
        let height = menuHeight > 0 ? menuHeight : 24
        camera = CGRect(x: screen.midX - 1, y: screen.maxY - height, width: 2, height: height)
        panel = CGRect(x: screen.midX - 230, y: camera.minY - 168, width: 460, height: height + 168)
        guard screen.contains(panel) else { return nil }
    }

    @MainActor static var current: NotchLayout? {
        NSScreen.screens.lazy.compactMap { screen in
            NotchLayout(screen: screen.frame, top: screen.safeAreaInsets.top,
                        left: screen.auxiliaryTopLeftArea, right: screen.auxiliaryTopRightArea)
        }.first
    }

    init?(screen: CGRect, top: CGFloat, left: CGRect?, right: CGRect?) {
        transparent = false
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
        if transparent {
            return capsulePath(expansion: t, width: Self.stripWidth, hover: 0)
        }
        let progress = max(0, presence)
        let x = bodyInset(expansion: t, presence: progress)
        let end = panel.width - x
        let h = camera.height + progress + Self.detailHeight * t
        let shoulder = min(6 * progress + 6 * t, h / 4)
        let radius = min(10 + 16 * t, h / 2)
        let path = CGMutablePath()
        path.move(to: CGPoint(x: x - shoulder, y: 0))
        // Each turn uses two mirrored cubics. Collinear controls give zero
        // curvature at the straight edges and matching tangents at the midpoint.
        func corner(_ vertex: CGPoint, to end: CGPoint) {
            let start = path.currentPoint
            func point(_ incoming: CGFloat, _ outgoing: CGFloat) -> CGPoint {
                CGPoint(x: vertex.x + incoming * (start.x - vertex.x) + outgoing * (end.x - vertex.x),
                        y: vertex.y + incoming * (start.y - vertex.y) + outgoing * (end.y - vertex.y))
            }
            path.addCurve(to: point(0.22, 0.22), control1: point(0.66, 0), control2: point(0.44, 0))
            path.addCurve(to: end, control1: point(0, 0.44), control2: point(0, 0.66))
        }
        corner(CGPoint(x: x, y: 0), to: CGPoint(x: x, y: shoulder))
        path.addLine(to: CGPoint(x: x, y: h - radius))
        corner(CGPoint(x: x, y: h), to: CGPoint(x: x + radius, y: h))
        path.addLine(to: CGPoint(x: end - radius, y: h))
        corner(CGPoint(x: end, y: h), to: CGPoint(x: end, y: h - radius))
        path.addLine(to: CGPoint(x: end, y: shoulder))
        corner(CGPoint(x: end, y: 0), to: CGPoint(x: end + shoulder, y: 0))
        path.closeSubpath()
        return path
    }
}
