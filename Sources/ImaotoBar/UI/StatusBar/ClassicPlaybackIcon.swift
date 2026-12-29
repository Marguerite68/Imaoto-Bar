import AppKit
import Combine
import SwiftUI

@MainActor
final class ClassicPlaybackIcon: NSView {
    static let spectrumWidth: CGFloat = 19 // Five 3 pt bars and four 1 pt gaps.
    private let feedback = NSImageView()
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
        bars.fixedRoundBars = true
        bars.capsuleWidth = 3
        bars.capsuleSpacing = 1
        bars.isHidden = true
        addSubview(bars)
        feedback.alphaValue = 0
        feedback.contentTintColor = .musicBlue
        addSubview(feedback)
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
        feedback.frame = bounds
    }

    func showFavoriteFeedback(_ name: String?) {
        if let name {
            feedback.image = NSImage(systemSymbolName: name, accessibilityDescription: nil)
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.2
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            feedback.animator().alphaValue = name == nil ? 0 : 1
            bars.animator().alphaValue = name == nil ? 1 : 0
            symbol.animator().alphaValue = name == nil ? 1 : 0
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateColor()
    }

    private func updateColor() {
        bars.applyMenuTint(tint)
    }

    deinit { tintTask?.cancel() }

    private func updateArtwork(_ presentation: StatusBarPresentation) {
        guard trackID != presentation.trackID || artworkURL != presentation.artworkURL else { return }
        tintTask?.cancel()
        let id = presentation.trackID
        trackID = id
        artworkURL = presentation.artworkURL
        tintTask = Task { [weak self, artworkURL] in
            let next: ArtworkTint
            if let artworkURL {
                next = await ArtworkTintCache.shared.tint(trackID: id, url: artworkURL)
            } else {
                next = .neutral
            }
            if next == .neutral {
                try? await Task.sleep(for: ArtworkTint.missingArtworkDelay)
            }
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

extension CapsuleSpectrumHostView {
    func applyMenuTint(_ tint: ArtworkTint) {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            let highContrast = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
            setTexture(tint.classicTexture(dark: dark, highContrast: highContrast), fallback: .labelColor)
        }
    }
}
