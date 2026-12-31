import CoreAudio
import AppKit
import SwiftUI

extension NotchHarness {
    static func testQualityDismissal() {
        let reason = AudioQualityUnavailableReason.unsupportedSource
        precondition(reason.rowLabel(language: .simplifiedChinese) == "Spotify暂不支持音质识别")
        precondition(reason.infoSymbol == "info.circle")
        precondition(reason.infoLabel(language: .simplifiedChinese) == "不再提示")
        for language in AppLanguage.allCases {
            precondition(reason.rowLabel(language: language).contains("Spotify"))
            let action = QualityExplanationView(reason: reason, language: language, hideUnsupportedDetails: {})
            let size = NSHostingView(rootView: action).fittingSize
            precondition(size.width >= 140 && size.width < 210 && size.height < 60, "Spotify action must stay compact")
        }
        let suite = "QualityDismissalTest-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: defaults)
        settings.audioQualityRecognitionEnabled = true
        let panel = NSPanel(contentRect: NSRect(x: 300, y: 300, width: 180, height: 80),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: QualityDetailsRow(state: .unavailable(.unsupportedSource),
            inNotch: true, hideUnsupportedDetails: { settings.hideUnsupportedQualityDetails = true }))
        host.frame = panel.contentView!.bounds
        panel.contentView!.addSubview(host)
        panel.orderFrontRegardless()
        defer { panel.orderOut(nil) }
        func settle() { RunLoop.current.run(until: Date().addingTimeInterval(0.3)) }
        func findButton(_ view: NSView) -> NotchInfoButton.Control? {
            if let button = view as? NotchInfoButton.Control { return button }
            return view.subviews.lazy.compactMap { findButton($0) }.first
        }
        settle()
        guard let button = findButton(host) else { fatalError("missing unsupported-source explanation button") }
        button.toggleExplanation()
        settle()
        precondition(button.popoverWindow?.isVisible == true)
        button.language = .english
        let explanation = button.popoverWindow?.contentViewController as? NSHostingController<QualityExplanationView>
        precondition(explanation?.rootView.reason == .unsupportedSource && explanation?.rootView.language == .english)
        guard let action = explanation?.rootView.hideUnsupportedDetails else { fatalError("missing hide action") }
        action()
        settle()
        precondition(button.popoverWindow == nil)
        precondition(settings.audioQualityRecognitionEnabled && settings.hideUnsupportedQualityDetails)
        precondition(AppSettings(defaults: defaults).hideUnsupportedQualityDetails)
        precondition(!settings.showsQualityDetails(for: .spotify) && settings.showsQualityDetails(for: .appleMusic))
        print("PASS: quality explanation action closes the popover and persists dismissal while keeping detection enabled")
    }

    static func testDisplays(_ settings: AppSettings, defaults: UserDefaults, qualityValue: VerifiedAudioQuality) {
        let frame = CGRect(x: -1600, y: -200, width: 1600, height: 900)
        let layout = NotchLayout(transparentScreen: frame, menuHeight: 24)!
        precondition(layout.compactPanel.midX == frame.midX && layout.compactPanel.maxY == frame.maxY)
        precondition(layout.compactPanel.width < 65 && layout.compactPanel.height == 24)
        precondition(layout.outline(expansion: 1).boundingBoxOfPath.minY == layout.compactHeight)
        let a = ImmersiveDisplay(id: "a", name: "Screen", layout: layout)
        let b = ImmersiveDisplay(id: "b", name: "Screen", layout: layout)
        let disabled = ImmersiveDisplay.updating([a,b], disabled: [], id: a.id, enabled: false)
        precondition(ImmersiveDisplay.enabled([a,b], excluding: disabled) == [b])
        precondition(ImmersiveDisplay.enabled([a], excluding: disabled) == [a])
        precondition(ImmersiveDisplay.updating([a,b], disabled: disabled, id: b.id, enabled: false) == disabled)
        precondition(ImmersiveDisplay.enabled([b,a], excluding: ["a","b"]) == [b])
        settings.disabledDisplays = disabled
        settings.announceTrack = false
        let restored = AppSettings(defaults: defaults)
        precondition(restored.disabledDisplays == disabled && !restored.announceTrack)
        settings.disabledDisplays = []
        settings.announceTrack = true
        print("PASS: display selection, fallback, persistence and offset transparent geometry")

        guard let screen = NSScreen.screens.first else { return }
        let provider = IdleProvider()
        let manager = NowPlayingManager(provider: provider)
        let quality = AudioQualityManager(mediaManager: manager, settings: settings,
                                          provider: TestQualityProvider(quality: qualityValue))
        func play(_ id: String) {
            provider.onMediaChanged?(MediaInfo(id: id, title: id, artist: "Artist", album: nil,
                                               application: .appleMusic, playbackState: .playing))
        }
        func wait(_ seconds: Double) { RunLoop.current.run(until: Date().addingTimeInterval(seconds)) }
        var starts = 0
        let spectrum = SpectrumSession(resolve: { _ in 123 }) { _, publish in
            starts += 1
            publish([0.1,0.2,0.7,0.2,0.1])
            try await Task.sleep(for: .seconds(30))
        }
        play("one")
        let strip = NotchLayout(transparentScreen: screen.frame.offsetBy(dx: 0, dy: -120), menuHeight: 24)!
        let panel = NotchPanel(layout: strip, manager: manager, settings: settings,
                               quality: quality, spectrum: spectrum, fullScreenCheck: { false })
        let other = NotchPanel(layout: layout, manager: manager, settings: settings,
                               quality: quality, spectrum: spectrum, fullScreenCheck: { false })
        panel.present()
        other.present()
        wait(0.6)
        precondition(starts == 1 && panel.frame.width == strip.compactPanel.width)
        @MainActor func findSpectrum(_ view: NSView) -> CapsuleSpectrumHostView? {
            if let bars = view as? CapsuleSpectrumHostView { return bars }
            for child in view.subviews {
                if let bars = findSpectrum(child) { return bars }
            }
            return nil
        }
        guard let bars = findSpectrum(panel.contentView!) else { fatalError("Missing transparent spectrum") }
        precondition(!panel.hasShadow && bars.layer?.shadowOpacity == 0, "Transparent spectrum must be shadow-free")
        checkRoundBars(bars, spacing: 2)
        other.setExpanded(true)
        wait(0.1)
        precondition(spectrum.meter.levels[2] == 0.7)
        other.detach()
        panel.appearance = NSAppearance(named: .aqua)
        play("two")
        wait(0.9)
        @MainActor func checkForeground(dark: Bool) {
            let view = panel.contentView!
            let image = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
            view.cacheDisplay(in: view.bounds, to: image)
            let scale = CGFloat(image.pixelsWide) / view.bounds.width
            let center = image.pixelsWide / 2
            precondition(image.colorAt(x: center, y: Int(scale * 2))!.alphaComponent == 0)
            func foreground(_ range: Range<Int>) -> CGFloat {
                var best: CGFloat = 0
                var value: CGFloat = 0
                for x in range {
                    for y in 0..<image.pixelsHigh {
                        let color = image.colorAt(x: x, y: y)!.usingColorSpace(.sRGB)!
                        if color.alphaComponent > best {
                            best = color.alphaComponent
                            value = color.greenComponent
                        }
                    }
                }
                precondition(best > 0.5)
                return value
            }
            let radius = Int(scale * 10)
            let text = foreground((center - radius)..<(center + radius))
            let bars = foreground((image.pixelsWide - Int(scale * 30))..<image.pixelsWide)
            precondition((text > 0.5) == dark && (bars > 0.5) == dark)
        }
        checkForeground(dark: false)
        panel.appearance = NSAppearance(named: .darkAqua)
        wait(0.65)
        checkForeground(dark: true)
        print("PASS: transparent menu area, light and dark title and spectrum")
        precondition(panel.frame.width == strip.stripPanel(titleWidth: NotchLayout.titleWidth("two")).width)
        play("Loyal")
        wait(2.8)
        precondition(panel.frame.width == strip.stripPanel(titleWidth: NotchLayout.titleWidth("Loyal")).width)
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            wait(1.0)
        } else {
            // Only the title crosses the centre four points, even when fully closed.
            @MainActor func titleAlpha() -> CGFloat {
                let view = panel.contentView!
                let rect = CGRect(x: view.bounds.midX - 2, y: 0, width: 4, height: view.bounds.height)
                let image = view.bitmapImageRepForCachingDisplay(in: rect)!
                view.cacheDisplay(in: rect, to: image)
                var sum: CGFloat = 0
                for x in 0..<image.pixelsWide {
                    for y in 0..<image.pixelsHigh {
                        sum += image.colorAt(x: x, y: y)!.alphaComponent
                    }
                }
                return sum
            }
            let full = titleAlpha()
            var partial = false
            for _ in 0..<25 {
                wait(0.04)
                let alpha = titleAlpha()
                if alpha > full * 0.02 && alpha < full * 0.95 { partial = true }
            }
            precondition(full > 0 && partial && titleAlpha() == 0, "Title must fade before disappearing")
            print("PASS: timed title dismissal renders intermediate opacity before closing")
        }
        precondition(panel.frame.width == strip.compactPanel.width)
        play(String(repeating: "Long title ", count: 10))
        wait(0.6)
        precondition(panel.frame.width == 220)
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            // Reverse direction before the long-to-short transition completes.
            // The spectrum must follow the latest title without continuing inward.
            @MainActor func spectrumEdge() -> CGFloat {
                let view = panel.contentView!
                let image = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
                view.cacheDisplay(in: view.bounds, to: image)
                let scale = CGFloat(image.pixelsWide) / view.bounds.width
                for x in (image.pixelsWide / 2..<image.pixelsWide).reversed() {
                    if image.colorAt(x: x, y: image.pixelsHigh / 2)!.alphaComponent > 0.25 {
                        return CGFloat(x + 1) / scale - view.bounds.midX
                    }
                }
                preconditionFailure("missing spectrum during rapid track change")
            }
            let target = NotchLayout.maxStripWidth / 2 - 7
            let first = spectrumEdge()
            wait(0.08)
            let second = spectrumEdge()
            precondition(abs(first - target) <= 2 && abs(second - target) <= 2,
                         "first reveal after dismissal: \(first), \(second), expected \(target)")
            for delay in [0.15, 0.08] {
                play("A")
                wait(delay)
                let start = spectrumEdge()
                play(String(repeating: "Another long title ", count: 8))
                var samples = [start]
                for _ in 0..<15 {
                    wait(0.04)
                    samples.append(spectrumEdge())
                }
                precondition(start < target && samples.min()! >= start - 4 && abs(samples.last! - target) <= 2,
                             "expected \(target) after reversal, got \(samples)")
            }
            for title in ["Short", "A much longer title", "B", "Medium length", "C", "Latest"] {
                play(title)
                wait(0.1)
            }
            wait(0.65)
            let latest = strip.stripPanel(titleWidth: NotchLayout.titleWidth("Latest"))
            precondition(panel.frame == latest && abs(spectrumEdge() - (latest.width / 2 - 7)) <= 2)
            print("PASS: interrupted title animation follows newest width")
        }
        panel.setExpanded(true)
        wait(0.6)
        precondition(panel.frame == strip.expandedPanel && spectrum.meter.levels[2] == 0)
        let canvas = panel.contentView!.subviews[0]
        precondition(abs(canvas.frame.maxY - panel.contentView!.bounds.maxY - strip.compactHeight) < 0.01,
                     "unexpected canvas offset \(canvas.frame)")
        play("during details")
        wait(0.1)
        panel.setExpanded(false)
        wait(0.7)
        precondition(panel.frame.width == strip.compactPanel.width)
        settings.announceTrack = false
        play("disabled")
        wait(0.6)
        precondition(panel.frame.width == strip.compactPanel.width)
        settings.announceTrack = true
        panel.detach()
        print("PASS: shared capture, consecutive track changes, transparent panel expansion and trimming")
    }
}
