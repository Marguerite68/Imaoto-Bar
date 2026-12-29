import AppKit
import Combine
import SwiftUI

struct SpectrumBars: View {
    static let width: CGFloat = 20.5
    let meter: SpectrumMeter
    let tint: ArtworkTint

    var transparent = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        SpectrumStrip(meter: meter, tint: tint, transparent: transparent,
                      scheme: scheme, contrast: contrast)
            .frame(width: transparent ? 23 : Self.width, height: 18)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

// Keep audio updates out of SwiftUI. The host interpolates between analysis frames.
private struct SpectrumStrip: NSViewRepresentable {
    let meter: SpectrumMeter
    let tint: ArtworkTint
    let transparent: Bool
    let scheme: ColorScheme
    let contrast: ColorSchemeContrast

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> CapsuleSpectrumHostView {
        let host = CapsuleSpectrumHostView(capsuleCount: 5)
        host.capsuleWidth = transparent ? 3 : 2.5
        if transparent { host.fixedRoundBars = true }
        host.capsuleSpacing = 2
        host.alphaValue = 1
        host.isPaused = true
        return host
    }

    func updateNSView(_ host: CapsuleSpectrumHostView, context: Context) {
        let coordinator = context.coordinator
        if transparent {
            host.applyMenuTint(tint)
        } else {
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
        var observation: AnyCancellable?
    }
}
