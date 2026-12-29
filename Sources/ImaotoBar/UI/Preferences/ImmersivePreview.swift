import SwiftUI

/// Uses the live notch's geometry and audio meter, with its own expansion state.
/// Rendering a preview never selects a capture source or creates a panel.
struct ImmersivePreview: View {
    @ObservedObject var manager: NowPlayingManager
    let sampleMedia: MediaInfo
    @ObservedObject var settings: AppSettings
    @ObservedObject var quality: AudioQualityManager
    let meter: SpectrumMeter
    @StateObject private var presentation = NotchState(present: true)
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var displayLayout: NotchLayout? = nil

    var body: some View {
        let layout = displayLayout ?? Self.sampleLayout

        GeometryReader { geometry in
            let scale = min(1, geometry.size.width / layout.panel.width)
            Button {
                presentation.expanded.toggle()
            } label: {
                NotchContentView(layout: layout, state: presentation, manager: manager,
                                 settings: settings, quality: quality, meter: meter, sampleMedia: sampleMedia)
                    .contentShape(NotchShape(layout: layout, animatableData: .init(
                        presentation.expanded ? 1 : 0, .init(layout.transparent
                            ? layout.stripPanel(titleWidth: presentation.titleWidth).width : 1, 0))))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L10n.text(presentation.expanded ? .collapsePreview : .expandPreview, language: settings.language))
            .accessibilityIdentifier("immersive-preview-toggle")
            .help(L10n.text(presentation.expanded ? .collapsePreview : .expandPreview, language: settings.language))
            .scaleEffect(scale, anchor: .topLeading)
            .frame(width: layout.panel.width * scale, height: layout.panel.height * scale, alignment: .topLeading)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .frame(height: presentation.expanded ? layout.panel.height : layout.compactHeight + 16)
        .clipped()
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .animation(reduceMotion ? nil : .spring(response: 0.38, dampingFraction: 0.82), value: presentation.expanded)
    }

    private static let sampleLayout = NotchLayout(
        screen: CGRect(x: 0, y: 0, width: 1024, height: 400), top: 32,
        left: CGRect(x: 0, y: 368, width: 422, height: 32),
        right: CGRect(x: 602, y: 368, width: 422, height: 32)
    )!
}
