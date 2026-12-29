import Foundation
#if canImport(AppKit) && !targetEnvironment(macCatalyst)
import AppKit
import QuartzCore

/// CALayer-backed NSView for rendering responsive spectrum capsule bars.
@available(macOS 14.0, *)
@MainActor
public final class CapsuleSpectrumHostView: NSView {
    public let capsuleCount: Int
    public var capsuleWidth: CGFloat = 4.0 { didSet { refreshGeometry() } }
    public var fixedRoundBars = false { didSet { refreshGeometry() } }
    public var capsuleSpacing: CGFloat = 3.0 { didSet { refreshGeometry() } }
    public private(set) var texture: CGImage?

    public var isPaused: Bool = false {
        didSet {
            if isPaused != oldValue {
                activeSolver = isPaused ? pauseSolver : playSolver
            }
        }
    }

    private let rootLayer = CALayer()
    private var capsuleLayers: [CALayer] = []
    private var follower: CapsuleSpringFollower
    private var targets: [Double]

    private let playSolver: CapsuleSpringSolver
    private let pauseSolver: CapsuleSpringSolver
    private var activeSolver: CapsuleSpringSolver {
        didSet {
            follower.solver = activeSolver
        }
    }

    private var frameLink: CADisplayLink?
    private var lastTick: CFTimeInterval = 0
    private var metrics: CapsuleMetrics?

    public init(
        capsuleCount: Int = 6,
        tuningProfile: TuningProfile = .default
    ) {
        let count = max(1, capsuleCount)
        self.capsuleCount = count
        self.playSolver = .fromDuration(
            tuningProfile.spring.duration,
            dampingFraction: tuningProfile.spring.damping
        )
        self.pauseSolver = .fromDuration(
            tuningProfile.spring.pauseDuration,
            dampingFraction: tuningProfile.spring.pauseDamping
        )
        self.activeSolver = self.playSolver
        self.follower = CapsuleSpringFollower(count: count, solver: self.playSolver)
        self.targets = [Double](repeating: 0.0, count: count)

        super.init(frame: .zero)

        wantsLayer = true
        layer = CALayer()
        layer?.masksToBounds = false
        rootLayer.masksToBounds = false
        layer?.addSublayer(rootLayer)

        buildLayers()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        MainActor.assumeIsolated {
            frameLink?.invalidate()
            frameLink = nil
        }
    }

    /// Updates the target spectrum values.
    public func update(values: [Float]) {
        for i in 0..<min(capsuleCount, values.count) {
            targets[i] = Double(min(1.0, max(0.0, values[i])))
        }
        wakeLink()
    }

    private func buildLayers() {
        capsuleLayers.forEach { $0.removeFromSuperlayer() }
        capsuleLayers = (0..<capsuleCount).map { _ in
            let l = CALayer()
            l.anchorPoint = CGPoint(x: 0.5, y: 0.5)
            l.actions = [
                "bounds": NSNull(),
                "position": NSNull(),
                "frame": NSNull(),
                "backgroundColor": NSNull(),
                "cornerRadius": NSNull()
            ]
            rootLayer.addSublayer(l)
            return l
        }
        setTexture(nil, fallback: .white)
        refreshGeometry()
    }

    public func setTexture(_ image: CGImage?, fallback: NSColor) {
        let background = image == nil ? fallback.cgColor : nil
        guard texture !== image || capsuleLayers.first?.backgroundColor != background else { return }
        let animate = window != nil && !isHidden &&
            !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion &&
            !NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
        texture = image
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for bar in capsuleLayers {
            if animate {
                // Fade the new surface over the current composite. A rapid skip
                // leaves the in-flight blend underneath until the new one is opaque.
                let overlay = CALayer()
                overlay.contents = image
                overlay.backgroundColor = background
                overlay.frame = bar.bounds
                overlay.contentsRect = bar.contentsRect
                bar.masksToBounds = true
                bar.addSublayer(overlay)
                let fade = CABasicAnimation(keyPath: "opacity")
                fade.fromValue = 0
                fade.toValue = 1
                fade.duration = 0.45
                fade.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                CATransaction.begin()
                CATransaction.setCompletionBlock { [weak bar, weak overlay] in
                    guard let bar, let overlay, bar.sublayers?.last === overlay else { return }
                    CATransaction.begin()
                    CATransaction.setDisableActions(true)
                    bar.contents = overlay.contents
                    bar.backgroundColor = overlay.backgroundColor
                    bar.masksToBounds = overlay.contents != nil
                    bar.sublayers = nil
                    CATransaction.commit()
                }
                overlay.add(fade, forKey: "artworkFade")
                CATransaction.commit()
            } else {
                bar.sublayers = nil
                bar.backgroundColor = background
                bar.masksToBounds = image != nil
                bar.contents = image
            }
        }
        CATransaction.commit()
        renderHeights()
    }

    public override func layout() {
        super.layout()
        updateBackingScale()
        refreshGeometry()
    }

    public override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        updateBackingScale()
        refreshGeometry()
        if window != nil {
            wakeLink()
        } else {
            frameLink?.invalidate()
            frameLink = nil
            lastTick = 0
        }
    }

    private func updateBackingScale() {
        let dpr = window?.backingScaleFactor ?? 2.0
        rootLayer.contentsScale = dpr
        for l in capsuleLayers {
            l.contentsScale = dpr
        }
    }

    private func refreshGeometry() {
        guard bounds.width > 0, bounds.height > 0, !capsuleLayers.isEmpty else { return }
        let m = CapsuleMetrics.centered(
            bounds: bounds,
            count: capsuleCount,
            capsuleWidth: capsuleWidth,
            capsuleSpacing: capsuleSpacing,
            widthExpansion: fixedRoundBars ? 0 : 0.145
        )
        metrics = m
        rootLayer.frame = bounds

        renderHeights()
    }

    private func renderHeights() {
        guard let m = metrics, !capsuleLayers.isEmpty else { return }
        let positions = follower.positions
        let width = CGFloat(capsuleCount) * (m.barWidth + m.spacing) - m.spacing + m.barWidth * m.widthExpansion
        let left = m.originX - m.barWidth * m.widthExpansion / 2

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for i in 0..<capsuleCount {
            var f = m.frame(for: i, normalizedHeight: CGFloat(positions[i]))
            let layer = capsuleLayers[i]
            if fixedRoundBars {
                // Snap both edges to the device grid. Subpixel heights on a
                // 1x display can otherwise flatten one cap more than the other.
                let scale = layer.contentsScale
                let height = max(f.width, (f.height * scale).rounded() / scale)
                f.origin.y = ((m.centerY - height / 2) * scale).rounded() / scale
                f.size.height = height
            }
            let center = CGPoint(x: f.midX, y: f.midY)
            if layer.position != center { layer.position = center }
            // Sample the fixed field in spectrum coordinates, never stretch it with the bar.
            if texture != nil || layer.sublayers != nil {
                let height = f.height / max(m.maxBarHeight, m.minHeight)
                layer.contentsRect = CGRect(x: (f.minX - left) / width, y: (1 - height) / 2,
                                            width: f.width / width, height: height)
            }
            layer.bounds = CGRect(x: 0, y: 0, width: f.width, height: f.height)
            if fixedRoundBars {
                // Clip the texture and every crossfade overlay with one capsule.
                let mask = layer.mask as? CAShapeLayer ?? CAShapeLayer()
                if mask.frame != layer.bounds || mask.path == nil {
                    mask.contentsScale = layer.contentsScale
                    mask.frame = layer.bounds
                    let radius = f.width / 2
                    mask.path = CGPath(roundedRect: layer.bounds, cornerWidth: radius,
                                       cornerHeight: radius, transform: nil)
                }
                if layer.mask == nil { layer.mask = mask }
                layer.cornerRadius = 0
            } else {
                if layer.mask != nil { layer.mask = nil }
                layer.cornerRadius = f.width * 0.5
            }
            if let overlays = layer.sublayers {
                for overlay in overlays {
                    overlay.frame = layer.bounds
                    overlay.contentsRect = layer.contentsRect
                }
            }
        }
        CATransaction.commit()
    }

    private func wakeLink() {
        if frameLink == nil, window != nil {
            let link = displayLink(target: self, selector: #selector(handleFrame(_:)))
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
            link.add(to: .current, forMode: .common)
            frameLink = link
        }
        frameLink?.isPaused = false
    }

    @objc private func handleFrame(_ link: CADisplayLink) {
        let now = link.timestamp
        let dt = (lastTick > 0) ? (now - lastTick) : (1.0 / 60.0)
        lastTick = now

        let effectiveTargets = isPaused ? [Double](repeating: 0.0, count: capsuleCount) : targets
        follower.step(targets: effectiveTargets, dt: min(dt, 0.1))
        renderHeights()

        if follower.isSettled(targets: effectiveTargets) {
            frameLink?.isPaused = true
            lastTick = 0
        }
    }
}

/// Backward compatibility and standard naming alias for CapsuleSpectrumHostView.
public typealias AlwaveSpectrumHostView = CapsuleSpectrumHostView
#endif
