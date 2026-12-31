import Darwin
import AppKit
import Foundation

private func hasVisiblePixels(_ image: NSImage) -> Bool {
    guard let tiff = image.tiffRepresentation,
          let bitmap = NSBitmapImageRep(data: tiff) else { return false }

    for y in 0..<bitmap.pixelsHigh {
        for x in 0..<bitmap.pixelsWide {
            if (bitmap.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.01 {
                return true
            }
        }
    }
    return false
}

@main
@MainActor
struct MenuBarSizingHarness {
    static func main() async {
        let text = "Blinding Lights · The Weeknd"
        let metrics = MarqueeMetrics.menuBar(text: text)
        guard metrics.textWidth > 0,
              metrics.viewportWidth > 0,
              metrics.viewportWidth <= MenuBarLayout.maximumTextWidth else {
            fputs("FAIL: menu-bar text metrics are invalid\n", stderr)
            exit(1)
        }

        let font = NSFont.systemFont(ofSize: MenuBarLayout.fontSize, weight: .medium)
        for sample in ["", "短标题", "12345678", "1234567🎵尾", String(repeating: "W", count: 50)] {
            for limit in [8, 20, 30] {
                let layout = MarqueeMetrics.menuBar(text: sample, maximumCharacters: limit)
                let width = TextMeasurer.width(of: String(sample.prefix(limit)), font: font)
                precondition(layout.viewportWidth == min(max(width, 1), MenuBarLayout.maximumTextWidth))
                precondition(layout.textWidth == TextMeasurer.width(of: sample, font: font))
            }
        }

        let artworkURL = URL(string: "https://example.com/cover.jpg")!
        let mediaInfo = MediaInfo(
            id: "display-mode-test",
            title: "Blinding Lights",
            artist: "The Weeknd",
            album: "After Hours",
            artworkURL: artworkURL,
            application: .appleMusic,
            playbackState: .playing
        )

        guard mediaInfo.replacingPlaybackState(with: .paused).artworkURL == artworkURL else {
            fputs("FAIL: changing playback state discarded the artwork URL\n", stderr)
            exit(1)
        }

        guard MenuBarDisplayMode.iconOnly.text(for: mediaInfo) == nil else {
            fputs("FAIL: icon-only mode emitted text\n", stderr)
            exit(1)
        }

        guard MenuBarDisplayMode.title.text(for: mediaInfo) == "Blinding Lights" else {
            fputs("FAIL: title mode did not emit the title\n", stderr)
            exit(1)
        }

        guard MenuBarDisplayMode.titleAndArtist.text(for: mediaInfo)
            == "Blinding Lights · The Weeknd" else {
            fputs("FAIL: title-and-artist mode emitted the wrong text\n", stderr)
            exit(1)
        }

        guard MenuBarDisplayMode.title.text(for: nil) == nil else {
            fputs("FAIL: no-media state emitted placeholder text\n", stderr)
            exit(1)
        }

        let visibleIdlePresentation = StatusBarPresentation(
            mediaInfo: nil,
            displayMode: .title,
            hideStatusItemWhenNoMedia: false
        )
        guard !visibleIdlePresentation.isHidden,
              visibleIdlePresentation.iconName == "zzz",
              visibleIdlePresentation.statusItemLength == 24 else {
            fputs("FAIL: idle status item did not retain its icon\n", stderr)
            exit(1)
        }

        let hiddenIdlePresentation = StatusBarPresentation(
            mediaInfo: nil,
            displayMode: .title,
            hideStatusItemWhenNoMedia: true
        )
        guard hiddenIdlePresentation.isHidden,
              hiddenIdlePresentation.statusItemLength == 0 else {
            fputs("FAIL: hide-when-idle setting did not hide the status item\n", stderr)
            exit(1)
        }

        let presentation = StatusBarPresentation(
            mediaInfo: mediaInfo,
            displayMode: .titleAndArtist,
            hideStatusItemWhenNoMedia: false
        )
        guard presentation.title == "Blinding Lights · The Weeknd",
              presentation.iconName == "music.note",
              presentation.shouldScroll,
              presentation.statusItemLength > 100 else {
            fputs("FAIL: status-item presentation omitted the title\n", stderr)
            exit(1)
        }

        let truncatedPresentation = StatusBarPresentation(
            mediaInfo: mediaInfo,
            displayMode: .titleAndArtist,
            hideStatusItemWhenNoMedia: false,
            maximumCharacters: 10,
            scrollingEnabled: false
        )
        let expectedTruncation = String(mediaInfo.menuBarText.prefix(10)) + "…"
        guard truncatedPresentation.title == expectedTruncation,
              !truncatedPresentation.shouldScroll else {
            fputs("FAIL: disabled scrolling did not truncate at the character limit\n", stderr)
            exit(1)
        }

        guard let loopPlan = MarqueeAnimationPlan.make(
            travelDistance: 100,
            mode: .loop,
            pointsPerSecond: 20
        ), loopPlan.values == [0, 0, -100],
           loopPlan.keyTimes[1].doubleValue == 2.0 / 7,
           loopPlan.duration == 7 else {
            fputs("FAIL: loop animation jumps instead of crossing its repeat boundary seamlessly\n", stderr)
            exit(1)
        }

        let seamlessLoopContent = MarqueeContentLayout.make(
            text: "Now Playing",
            viewportWidth: 60,
            mode: .loop,
            fontWeight: .medium
        )
        guard seamlessLoopContent.renderedText
            == "Now Playing\(MarqueeContentLayout.loopSeparator)Now Playing",
              seamlessLoopContent.travelDistance > 0 else {
            fputs("FAIL: loop mode does not render adjacent text copies\n", stderr)
            exit(1)
        }

        let templateTextImage = MenuBarTemplateImageRenderer.textImage(
            text: seamlessLoopContent.renderedText,
            font: .systemFont(ofSize: MenuBarLayout.fontSize, weight: .medium),
            height: 17
        )
        guard templateTextImage.isTemplate,
              templateTextImage.size.width > 0,
              templateTextImage.size.height == 17,
              hasVisiblePixels(templateTextImage) else {
            fputs("FAIL: marquee text is not rendered as a system-tinted template image\n", stderr)
            exit(1)
        }

        let fallbackBadgeImage = MenuBarTemplateImageRenderer.qualityBadgeImage(
            tier: .lossless,
            size: CGSize(width: AudioQualityTier.lossless.badgeWidth, height: 14)
        )
        guard fallbackBadgeImage.isTemplate,
              fallbackBadgeImage.size.width == AudioQualityTier.lossless.badgeWidth,
              hasVisiblePixels(fallbackBadgeImage) else {
            fputs("FAIL: fallback quality badge is not a system-tinted template image\n", stderr)
            exit(1)
        }

        guard let pingPongPlan = MarqueeAnimationPlan.make(
            travelDistance: 100,
            mode: .pingPong,
            pointsPerSecond: 20
        ), pingPongPlan.values == [0, 0, -100, -100, 0],
           pingPongPlan.duration == 13 else {
            fputs("FAIL: ping-pong animation does not pause at both ends\n", stderr)
            exit(1)
        }

        let provider = HarnessMediaProvider()
        let manager = NowPlayingManager(provider: provider)
        let settings = AppSettings(
            transientDisplayMode: .titleAndArtist,
            hideStatusItemWhenNoMedia: false
        )
        var observedPresentation: StatusBarPresentation?
        let observer = StatusBarPresentationObserver(
            manager: manager,
            settings: settings
        ) { observedPresentation = $0 }

        guard observedPresentation?.isHidden == false else {
            fputs("FAIL: default idle setting unexpectedly hid the status item\n", stderr)
            exit(1)
        }

        let domain = "ImaotoBar-test-\(UUID().uuidString)"
        let isolatedDefaults = UserDefaults(suiteName: domain)!
        defer { isolatedDefaults.removePersistentDomain(forName: domain) }
        let defaultSettings = AppSettings(defaults: isolatedDefaults)
        precondition(defaultSettings.maximumCharacters == 20)
        let limits = MarqueeSettingRange.self
        for (input, expected) in [(-1, limits.minimumCharacters), (0, 20), (12, 12), (99, limits.maximumCharacters)] {
            defaultSettings.maximumCharacters = input
            precondition(AppSettings(defaults: isolatedDefaults).maximumCharacters == expected)
        }
        defaultSettings.maximumCharacters = 20
        guard defaultSettings.hideStatusItemWhenNoMedia == false else {
            fputs("FAIL: hide-when-idle setting is not off by default\n", stderr)
            exit(1)
        }
        guard defaultSettings.audioQualityRecognitionEnabled == false else {
            fputs("FAIL: audio-quality recognition is not off by default\n", stderr)
            exit(1)
        }
        guard defaultSettings.mediaSourcePriority == [.appleMusic, .spotify] else {
            fputs("FAIL: media-source priority does not use the expected default order\n", stderr)
            exit(1)
        }

        defaultSettings.mediaSourcePriority = [.spotify, .appleMusic]
        let reloadedSettings = AppSettings(defaults: isolatedDefaults)
        guard reloadedSettings.mediaSourcePriority == [.spotify, .appleMusic] else {
            fputs("FAIL: media-source priority was not persisted\n", stderr)
            exit(1)
        }

        // Dismissing unsupported-source details must survive a restart without
        // disabling detection or hiding any Apple Music quality state.
        precondition(!defaultSettings.hideUnsupportedQualityDetails)
        defaultSettings.audioQualityRecognitionEnabled = true
        precondition(defaultSettings.showsQualityDetails(for: .spotify))
        defaultSettings.hideUnsupportedQualityDetails = true
        let dismissedSettings = AppSettings(defaults: isolatedDefaults)
        precondition(dismissedSettings.audioQualityRecognitionEnabled)
        precondition(!dismissedSettings.showsQualityDetails(for: .spotify))
        precondition(dismissedSettings.showsQualityDetails(for: .appleMusic))
        dismissedSettings.audioQualityRecognitionEnabled = false
        precondition(!dismissedSettings.showsQualityDetails(for: .appleMusic))
        dismissedSettings.audioQualityRecognitionEnabled = true
        precondition(!dismissedSettings.showsQualityDetails(for: .spotify))
        precondition(dismissedSettings.showsQualityDetails(for: .appleMusic))
        for language in AppLanguage.allCases {
            precondition(!L10n.text(.doNotShowAgain, language: language).isEmpty)
        }

        guard AudioQualityDetailsState(
            recognitionEnabled: false,
            quality: nil,
            unavailableReason: .noPlaybackEvidence
        ) == .hidden else {
            fputs("FAIL: disabled recognition still exposed quality details\n", stderr)
            exit(1)
        }
        guard DetailsPanelLayout.height(recognitionEnabled: true) < 154,
              DetailsPanelLayout.artworkSize(recognitionEnabled: true) > 84,
              DetailsPanelLayout.height(recognitionEnabled: true)
                == DetailsPanelLayout.artworkSize(recognitionEnabled: true)
                    + DetailsPanelLayout.padding * 2 else {
            fputs("FAIL: quality detail layout does not use equal outer spacing\n", stderr)
            exit(1)
        }

        let shortDetailsMedia = MediaInfo(
            id: "short-details",
            title: "Year N",
            artist: "Mii",
            album: "Year N - Single",
            application: .appleMusic,
            playbackState: .playing
        )
        let longDetailsMedia = MediaInfo(
            id: "long-details",
            title: String(repeating: "A long title for the details panel ", count: 4),
            artist: "A long artist name for the details panel",
            album: "A long album name for the details panel",
            application: .appleMusic,
            playbackState: .playing
        )
        for recognition in [true, false] {
            let short = DetailsPanelLayout.contentSize(for: shortDetailsMedia, recognitionEnabled: recognition)
            let long = DetailsPanelLayout.contentSize(for: longDetailsMedia, recognitionEnabled: recognition)
            precondition(short == long && short.width == 420)
            let radius = DetailsPanelLayout.artworkRadius(recognitionEnabled: recognition)
            precondition(abs(radius - (recognition ? 11.2 : 8.4)) < 0.001)
            let inset = DetailsPanelLayout.padding
            precondition(inset == 20 && short.height == (recognition ? 152 : 124))
            precondition(DetailsPanelLayout.panelRadius(for: short) == radius + inset)
        }

        for speed in stride(from: 12.0, through: 60.0, by: 2) {
            precondition(MarqueeSettingRange.snappedSpeed(speed + 0.9) == speed)
            precondition(MarqueeSettingRange.snappedSpeed(speed - 0.9) == speed)
        }
        precondition(MarqueeSettingRange.snappedSpeed(0) == 12)
        precondition(MarqueeSettingRange.snappedSpeed(80) == 60)

        let suite = "ScrollTest-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let speeds = AppSettings(defaults: defaults)
        precondition(speeds.scrollingSpeed == 28 && speeds.immersiveScrollingSpeed == 30)
        speeds.scrollingSpeed = 18
        speeds.immersiveScrollingSpeed = 52
        let restored = AppSettings(defaults: defaults)
        precondition(restored.scrollingSpeed == 18 && restored.immersiveScrollingSpeed == 52)
        let faster = TrackScrollPlan(titleWidth: 328, artistWidth: 238, viewport: 200, speed: restored.immersiveScrollingSpeed)
        precondition(faster.offset(distance: faster.artistDistance, elapsed: 2) == 104)
        let pair = TrackScrollPlan(titleWidth: 328, artistWidth: 238, viewport: 200)
        precondition(pair.duration == 12.8 && TrackScrollPlan.hold == 2)
        for distance in [pair.titleDistance, pair.artistDistance] {
            precondition(pair.offset(distance: distance, elapsed: 2) == 60)
            precondition(pair.offset(distance: distance, elapsed: pair.duration) == distance)
        }
        precondition(pair.offset(distance: pair.artistDistance, elapsed: 10) == 270)
        precondition(pair.offset(distance: pair.titleDistance, elapsed: 10) == 300)
        precondition(pair.offset(distance: pair.titleDistance, elapsed: 11.5) < 345)
        precondition(abs(pair.offset(distance: pair.titleDistance, elapsed: 12) - 355.5) < 0.001)
        var previousOffset: CGFloat = 336
        var previousStep: CGFloat = 0.25
        for frame in 1...192 {
            let offset = pair.offset(distance: pair.titleDistance, elapsed: 11.2 + Double(frame) / 120)
            let step = offset - previousOffset
            precondition(step >= 0 && step <= previousStep + 1e-9)
            previousOffset = offset
            previousStep = step
        }
        for solo in [
            TrackScrollPlan(titleWidth: 200, artistWidth: 328, viewport: 200),
            TrackScrollPlan(titleWidth: 328, artistWidth: 180, viewport: 200)
        ] {
            precondition(solo.duration == 12)
            for distance in [solo.titleDistance, solo.artistDistance] {
                precondition(solo.offset(distance: distance, elapsed: 11.9) == (distance == 0 ? 0 : 357))
                precondition(solo.offset(distance: distance, elapsed: 12) == distance)
            }
        }
        precondition(TrackScrollPlan(titleWidth: 90, artistWidth: 80, viewport: 200).duration == 0)
        print("PASS: synchronized laps, waiting, braking, static short lines and constant panel width")

        let idleDetailsSize = DetailsPanelLayout.contentSize(
            for: nil,
            recognitionEnabled: false
        )
        let accessibilityIdleDetailsSize = DetailsPanelLayout.contentSize(
            for: nil,
            recognitionEnabled: true
        )
        guard idleDetailsSize == DetailsPanelLayout.idleContentSize,
              accessibilityIdleDetailsSize == idleDetailsSize,
              idleDetailsSize.width < DetailsPanelLayout.mediaWidth,
              idleDetailsSize.height < DetailsPanelLayout.height(recognitionEnabled: false) else {
            fputs("FAIL: idle details panel does not shrink to its centered message\n", stderr)
            exit(1)
        }

        await checkAudioQuality(mediaInfo: mediaInfo, presentation: presentation)

        settings.hideStatusItemWhenNoMedia = true
        guard observedPresentation?.isHidden == true else {
            fputs("FAIL: live hide-when-idle setting used a stale value\n", stderr)
            exit(1)
        }

        settings.hideStatusItemWhenNoMedia = false

        provider.publish(mediaInfo)
        guard observedPresentation?.title == "Blinding Lights · The Weeknd",
              observedPresentation?.iconName == "music.note" else {
            fputs("FAIL: status item used the previous media state\n", stderr)
            exit(1)
        }

        settings.displayMode = .iconOnly
        guard observedPresentation?.title.isEmpty == true else {
            fputs("FAIL: icon-only selection used the previous display mode\n", stderr)
            exit(1)
        }

        settings.displayMode = .title
        guard observedPresentation?.title == "Blinding Lights" else {
            fputs("FAIL: title selection used the previous display mode\n", stderr)
            exit(1)
        }

        settings.maximumCharacters = 8
        settings.scrollingEnabled = false
        guard observedPresentation?.title == String(mediaInfo.title.prefix(8)) + "…",
              observedPresentation?.shouldScroll == false else {
            fputs("FAIL: live character-limit settings used stale values\n", stderr)
            exit(1)
        }

        settings.scrollingEnabled = true
        settings.marqueeMode = .pingPong
        settings.scrollingSpeed = 42
        settings.fontWeight = .bold
        guard observedPresentation?.title == mediaInfo.title,
              observedPresentation?.shouldScroll == true,
              observedPresentation?.marqueeMode == .pingPong,
              observedPresentation?.scrollingSpeed == 42,
              observedPresentation?.fontWeight == .bold else {
            fputs("FAIL: live marquee settings used stale values\n", stderr)
            exit(1)
        }

        provider.publish(mediaInfo.replacingPlaybackState(with: .paused))
        guard observedPresentation?.iconName == "pause.fill" else {
            fputs("FAIL: pause icon used the previous playback state\n", stderr)
            exit(1)
        }

        withExtendedLifetime(observer) {}

        print("PASS: marquee size, display modes, and status-item presentation are valid")
    }
}

@MainActor
final class HarnessMediaProvider: MediaProvider {
    let identifier = "harness"
    var onIssuesChanged: (([MediaSource: MediaIssue]) -> Void)?
    var onMediaChanged: ((MediaInfo?) -> Void)?

    func currentMedia() async -> MediaInfo? { nil }
    func startMonitoring() {}
    func stopMonitoring() {}

    func publish(_ mediaInfo: MediaInfo?) {
        onMediaChanged?(mediaInfo)
    }
}
