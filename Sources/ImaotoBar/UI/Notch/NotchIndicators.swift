import AppKit
import SwiftUI

struct NotchBadge: View {
    let tier: AudioQualityTier

    var body: some View {
        if let image = AudioQualityBadgeAsset.image(for: tier) {
            Image(nsImage: image)
                .renderingMode(.template)
                .foregroundStyle(.white)
                .accessibilityLabel(tier.displayName)
        }
    }
}

struct SpectrumBars: View {
    private static let barWidth: CGFloat = 2.5
    private static let spacing: CGFloat = 2
    static let width = 5 * barWidth + 4 * spacing
    @ObservedObject var meter: SpectrumMeter

    var body: some View {
        let levels = meter.levels
        HStack(spacing: Self.spacing) {
            ForEach(levels.indices, id: \.self) { i in
                Capsule()
                    .frame(width: Self.barWidth, height: 2 + levels[i] * 16)
            }
        }
        .frame(height: 18)
        .opacity(levels.contains(where: { $0 > 0 }) ? 1 : 0)
        .animation(.linear(duration: 0.075), value: levels)
        .accessibilityHidden(true)
    }
}
