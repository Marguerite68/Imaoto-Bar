import AppKit
import Combine
import SwiftUI

@MainActor
final class ClassicPlaybackIcon: NSView {
    private let symbol = NSImageView()
    private let bars = CapsuleSpectrumHostView(capsuleCount: 5)
    private var observation: AnyCancellable?
    private weak var session: SpectrumSession?
    private var contrastObserver: AnyCancellable?
    private var tintTask: Task<Void, Never>?
    private var trackID: String?
    private var artworkURL: URL?
    private var tint = ArtworkTint.neutral
    private var iconName: String?

    override init(frame: NSRect) {
        super.init(frame: frame)
        symbol.imageScaling = .scaleProportionallyDown
        addSubview(symbol)
        bars.capsuleWidth = 2
        bars.capsuleSpacing = 1.5
        bars.isHidden = true
        addSubview(bars)
        contrastObserver = NSWorkspace.shared.notificationCenter
            .publisher(for: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.updateColor() }
        updateColor()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        symbol.frame = bounds
        bars.frame = bounds
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateColor()
    }

    private func updateColor() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            bars.barColor = tint.classicColor(dark: dark,
                highContrast: NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast) ?? .labelColor
        }
    }

    deinit { tintTask?.cancel() }

    private func updateArtwork(_ presentation: StatusBarPresentation) {
        guard trackID != presentation.trackID || artworkURL != presentation.artworkURL else { return }
        tintTask?.cancel()
        let id = presentation.trackID
        trackID = id
        artworkURL = presentation.artworkURL
        guard let url = artworkURL else {
            tint = .neutral
            updateColor()
            return
        }
        tintTask = Task { [weak self] in
            let next = await ArtworkTintCache.shared.tint(trackID: id, url: url)
            guard !Task.isCancelled, let self else { return }
            self.tint = next
            self.updateColor()
        }
    }

    func clear() {
        guard observation != nil else { return }
        tintTask?.cancel()
        trackID = nil
        tint = .neutral
        updateColor()
        observation = nil
        session = nil
        bars.isHidden = true
        symbol.isHidden = false
        bars.update(values: Array(repeating: 0, count: 5))
    }

    func update(_ presentation: StatusBarPresentation, spectrum: SpectrumSession) {
        if iconName != presentation.iconName {
            iconName = presentation.iconName
            let image = NSImage(systemSymbolName: presentation.iconName, accessibilityDescription: "ImaotoBar")
            image?.isTemplate = true
            symbol.image = image
        }
        guard presentation.isPlaying else {
            clear()
            return
        }
        updateArtwork(presentation)
        guard session !== spectrum else { return }
        session = spectrum
        observation = spectrum.meter.$levels.combineLatest(spectrum.$issue)
            .sink { [weak self] levels, issue in
                guard let self else { return }
                self.symbol.isHidden = issue == nil
                self.bars.isHidden = issue != nil
                self.bars.isPaused = !levels.contains { $0 > 0 }
                self.bars.update(values: levels.map { Float($0) })
            }
    }
}

struct ClassicPlaybackIconPreview: NSViewRepresentable {
    let presentation: StatusBarPresentation
    let spectrum: SpectrumSession

    func makeNSView(context: Context) -> ClassicPlaybackIcon { ClassicPlaybackIcon(frame: .zero) }

    func updateNSView(_ view: ClassicPlaybackIcon, context: Context) {
        view.update(presentation, spectrum: spectrum)
    }
}

extension ArtworkTint {
    // The menu bar is translucent. Allow headroom for wallpaper rather than
    // assuming its background is pure black or white.
    func classicColor(dark: Bool, highContrast: Bool) -> NSColor? {
        guard !highContrast, max(red, green, blue) - min(red, green, blue) >= 0.05 else { return nil }
        let background: CGFloat = dark ? 0.12 : 0.65
        func linear(_ value: CGFloat) -> CGFloat {
            value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        for step in 0...12 {
            let offset = CGFloat(step) * (dark ? 0.025 : -0.025)
            let r = min(1, max(0, red + offset))
            let g = min(1, max(0, green + offset))
            let b = min(1, max(0, blue + offset))
            let luminance = 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
            let contrast = dark ? (luminance + 0.05) / (background + 0.05)
                                : (background + 0.05) / (luminance + 0.05)
            if contrast >= 3 {
                return NSColor(srgbRed: r, green: g, blue: b, alpha: 1)
            }
        }
        return nil
    }
}
