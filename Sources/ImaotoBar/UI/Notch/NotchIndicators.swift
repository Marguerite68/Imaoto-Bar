import AppKit
import Combine
import SwiftUI

struct SpectrumBars: View {
    static let width: CGFloat = 20.5
    let meter: SpectrumMeter
    let tint: ArtworkTint

    var body: some View {
        SpectrumStrip(meter: meter, tint: tint)
            .frame(width: Self.width, height: 18)
            .accessibilityHidden(true)
    }
}

// Keep the high-frequency subscription out of the SwiftUI hierarchy. Only the five
// layer bounds change between audio frames, even while the parent mask animates.
private struct SpectrumStrip: NSViewRepresentable {
    let meter: SpectrumMeter
    let tint: ArtworkTint

    func makeNSView(context: Context) -> StripView { StripView(frame: .zero) }
    func updateNSView(_ view: StripView, context: Context) {
        view.apply(tint)
        view.bind(meter)
    }

    final class StripView: NSView {
        private var bars: [CALayer] = []
        private weak var meter: SpectrumMeter?
        private var currentTint: ArtworkTint?
        private var observation: AnyCancellable?

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            for index in 0..<5 {
                let bar = CALayer()
                bar.backgroundColor = ArtworkTint.neutral.color
                bar.cornerRadius = 1.25
                bar.opacity = 0
                bar.bounds = CGRect(x: 0, y: 0, width: 2.5, height: 0)
                bar.position = CGPoint(x: 1.25 + CGFloat(index) * 4.5, y: 9)
                layer?.addSublayer(bar)
                bars.append(bar)
            }
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        func apply(_ tint: ArtworkTint) {
            guard currentTint != tint else { return }
            CATransaction.begin()
            CATransaction.setDisableActions(currentTint == nil || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
            CATransaction.setAnimationDuration(0.35)
            let color = tint.color
            for bar in bars { bar.backgroundColor = color }
            CATransaction.commit()
            currentTint = tint
        }

        func bind(_ meter: SpectrumMeter) {
            guard self.meter !== meter else { return }
            self.meter = meter
            observation = meter.$levels.sink { [weak self] values in
                self?.drawLevels(values)
            }
        }

        private func drawLevels(_ values: [CGFloat]) {
            let silent = !values.contains { $0 > 0 }
            CATransaction.begin()
            CATransaction.setAnimationDuration(silent ? 0.15 : 0.075)
            CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeOut))
            for (bar, level) in zip(bars, values) {
                let opacity: Float = silent ? 0 : 1
                if bar.opacity != opacity { bar.opacity = opacity }
                let height = silent ? 0 : 2 + level * 16
                if bar.bounds.height != height { bar.bounds.size.height = height }
            }
            CATransaction.commit()
        }
    }
}
