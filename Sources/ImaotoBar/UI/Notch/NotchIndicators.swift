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
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

// Keep audio updates out of SwiftUI. The host interpolates between analysis frames.
private struct SpectrumStrip: NSViewRepresentable {
    let meter: SpectrumMeter
    let tint: ArtworkTint

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> CapsuleSpectrumHostView {
        let host = CapsuleSpectrumHostView(capsuleCount: 5)
        host.capsuleWidth = 2.5
        host.capsuleSpacing = 2
        host.alphaValue = 1
        host.isPaused = true
        return host
    }

    func updateNSView(_ host: CapsuleSpectrumHostView, context: Context) {
        let coordinator = context.coordinator
        if coordinator.tint != tint {
            coordinator.tint = tint
            host.setTexture(tint.notch, fallback: NSColor(white: 0.56, alpha: 1))
        }
        guard coordinator.meter !== meter else { return }
        coordinator.meter = meter
        coordinator.observation = meter.$levels.sink { [weak host] values in
            guard let host else { return }
            let silent = !values.contains { $0 > 0 }
            host.isPaused = silent
            host.update(values: values.map { Float($0) })
        }
    }

    final class Coordinator {
        weak var meter: SpectrumMeter?
        var tint: ArtworkTint?
        var observation: AnyCancellable?
    }
}
