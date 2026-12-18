import AppKit

struct NotchLayout: Equatable {
    let camera: CGRect
    let panel: CGRect
    let wing: CGFloat = 48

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
        // Keep the window stationary during spring overshoot, including on offset displays.
        let width = camera.width + 2 * max(90, ceil((460 - camera.width) / 2))
        panel = CGRect(x: camera.midX - width / 2, y: camera.minY - 168,
                       width: width, height: top + 168)
        guard screen.contains(panel) else { return nil }
    }

    // Local coordinates start at the top. Each shoulder turns inward from the screen edge.
    func outline(expansion: CGFloat) -> CGPath {
        let t = max(0, expansion)
        let half = camera.width / 2 + wing
        let x = panel.width / 2 - half - (panel.width / 2 - 30 - half) * t
        let end = panel.width - x
        let h = camera.height + 144 * t
        let shoulder = min(6 + 6 * t, h / 4)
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
