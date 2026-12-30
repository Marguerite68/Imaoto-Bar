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

        let isolatedDefaults = UserDefaults(suiteName: "ImaotoBar-test-\(UUID().uuidString)")!
        let defaultSettings = AppSettings(defaults: isolatedDefaults)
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

        let losslessQuality = VerifiedAudioQuality(
            tier: .lossless,
            sampleRate: 44_100,
            bitDepth: 16,
            bitRate: nil,
            evidenceDescription: "无损",
            providerIdentifier: "harness"
        )
        let qualityPresentation = StatusBarPresentation(
            mediaInfo: mediaInfo,
            displayMode: .title,
            audioQuality: losslessQuality
        )
        guard qualityPresentation.qualityBadge == .lossless,
              qualityPresentation.qualityBadgeWidth > 0,
              qualityPresentation.statusItemLength > presentation.statusItemLength - 100 else {
            fputs("FAIL: verified quality did not produce a menu-bar badge\n", stderr)
            exit(1)
        }

        let iconOnlyQualityPresentation = StatusBarPresentation(
            mediaInfo: mediaInfo,
            displayMode: .iconOnly,
            audioQuality: losslessQuality
        )
        guard iconOnlyQualityPresentation.statusItemLength
                >= MenuBarLayout.horizontalPadding * 2
                    + MenuBarLayout.iconWidth
                    + iconOnlyQualityPresentation.qualityBadgeWidth else {
            fputs("FAIL: icon-only quality badge overlaps the media icon\n", stderr)
            exit(1)
        }

        for label in ["杜比全景声", "杜比全景聲", "Dolby Atmos", "ドルビーアトモス", " DOLBY ATMOS "] {
            guard let atmos = AppleMusicAccessibilityQualityProvider.parseQuality(
                from: [label, "24-bit / 96 kHz"], providerIdentifier: "harness"
            ), atmos.tier == .dolbyAtmos, atmos.sampleRate == nil, atmos.bitDepth == nil,
               atmos.bitRate == nil else {
                fputs("FAIL: Dolby Atmos playback label was parsed incorrectly\n", stderr)
                exit(1)
            }
            let presentation = StatusBarPresentation(mediaInfo: mediaInfo, displayMode: .iconOnly, audioQuality: atmos)
            precondition(presentation.qualityBadge == .dolbyAtmos)
            precondition(presentation.statusItemLength >= MenuBarLayout.horizontalPadding * 2
                + MenuBarLayout.iconWidth + AudioQualityTier.dolbyAtmos.badgeWidth)
        }
        for hint in ["Dolby Audio", "Dolby Atmos Off", "Available in Dolby Atmos", "下载杜比全景声", "空间音频"] {
            precondition(AppleMusicAccessibilityQualityProvider.parseQuality(
                from: [hint], providerIdentifier: "harness"
            ) == nil)
        }

        let parsedHiRes = AppleMusicAccessibilityQualityProvider.parseQuality(
            from: ["Hi-Res Lossless", "24-bit / 96 kHz"],
            providerIdentifier: "harness"
        )
        guard parsedHiRes?.tier == .hiResLossless,
              parsedHiRes?.bitDepth == 24,
              parsedHiRes?.sampleRate == 96_000 else {
            fputs("FAIL: Hi-Res accessibility evidence was parsed incorrectly\n", stderr)
            exit(1)
        }

        guard AppleMusicAccessibilityQualityProvider.parseQuality(
            from: ["24-bit / 96 kHz"],
            providerIdentifier: "harness"
        ) == nil else {
            fputs("FAIL: resolution without lossless evidence produced a badge\n", stderr)
            exit(1)
        }

        guard let atmosQuality = AppleMusicAccessibilityQualityProvider.parseQuality(
            from: ["杜比全景声"], providerIdentifier: "harness"
        ) else { fatalError("Missing Atmos playback badge") }
        let backgroundProvider = SequenceAudioQualityProvider(results: [
            .verified(losslessQuality),
            .verified(atmosQuality),
            .verified(losslessQuality),
            .unavailable(.providerUnavailable)
        ])
        let backgroundSettings = AppSettings(
            transientDisplayMode: .title,
            audioQualityRecognitionEnabled: true
        )
        let backgroundMediaProvider = HarnessMediaProvider()
        let backgroundMediaManager = NowPlayingManager(provider: backgroundMediaProvider)
        let backgroundQualityManager = AudioQualityManager(
            mediaManager: backgroundMediaManager,
            settings: backgroundSettings,
            provider: backgroundProvider,
            isAccessibilityTrusted: { true }
        )
        backgroundMediaProvider.publish(mediaInfo)
        await backgroundQualityManager.refresh()
        precondition(backgroundQualityManager.quality == losslessQuality)
        try? await Task.sleep(for: .milliseconds(800))
        precondition(backgroundQualityManager.quality == atmosQuality)
        try? await Task.sleep(for: .milliseconds(1000))
        precondition(backgroundQualityManager.quality == losslessQuality)
        try? await Task.sleep(for: .milliseconds(1500))
        precondition(backgroundQualityManager.unavailableReason == .providerUnavailable)
        guard backgroundQualityManager.quality == losslessQuality else {
            fputs("FAIL: closing the Music window discarded verified quality for the same track\n", stderr)
            exit(1)
        }
        let nextTrack = MediaInfo(
            id: "next-track",
            title: "Next Track",
            artist: "Artist",
            album: nil,
            application: .appleMusic,
            playbackState: .playing
        )
        backgroundMediaProvider.publish(nextTrack)
        guard backgroundQualityManager.quality == nil else {
            fputs("FAIL: cached quality leaked into the next background track\n", stderr)
            exit(1)
        }

        let pauseProvider = SequenceAudioQualityProvider(results: [
            .verified(losslessQuality), .unavailable(.noPlaybackEvidence),
            .unavailable(.providerUnavailable), .verified(atmosQuality),
            .unavailable(.noPlaybackEvidence), .unavailable(.noPlaybackEvidence),
            .unavailable(.noPlaybackEvidence), .unavailable(.noPlaybackEvidence)
        ])
        let pauseSettings = AppSettings(
            transientDisplayMode: .title,
            audioQualityRecognitionEnabled: true
        )
        let pauseMediaProvider = HarnessMediaProvider()
        let pauseMediaManager = NowPlayingManager(provider: pauseMediaProvider)
        let pauseQualityManager = AudioQualityManager(
            mediaManager: pauseMediaManager,
            settings: pauseSettings,
            provider: pauseProvider,
            isAccessibilityTrusted: { true }
        )
        let paused = mediaInfo.replacingPlaybackState(with: .paused)
        pauseMediaProvider.publish(paused)
        await pauseQualityManager.refresh()
        precondition(pauseQualityManager.quality == nil && pauseQualityManager.unavailableReason == .paused)
        pauseMediaProvider.publish(mediaInfo)
        await pauseQualityManager.refresh()
        await pauseQualityManager.refresh()
        pauseMediaProvider.publish(mediaInfo.replacingPlaybackState(with: .paused))
        await pauseQualityManager.refresh()
        guard pauseQualityManager.quality == losslessQuality else {
            fputs("FAIL: pausing discarded verified quality for the current track\n", stderr)
            exit(1)
        }

        pauseMediaProvider.publish(nil)
        precondition(pauseQualityManager.quality == nil)
        pauseMediaProvider.publish(paused)
        precondition(pauseQualityManager.quality == losslessQuality)
        try? await Task.sleep(for: .milliseconds(650))
        pauseMediaProvider.publish(mediaInfo)
        precondition(pauseQualityManager.quality == losslessQuality)
        try? await Task.sleep(for: .milliseconds(800))
        precondition(pauseQualityManager.quality == atmosQuality)
        pauseMediaProvider.publish(paused)
        pauseMediaProvider.publish(mediaInfo)
        try? await Task.sleep(for: .milliseconds(800))
        precondition(pauseQualityManager.quality == atmosQuality)
        try? await Task.sleep(for: .milliseconds(1000))
        precondition(pauseQualityManager.quality == nil && pauseQualityManager.unavailableReason == .noPlaybackEvidence)
        pauseMediaProvider.publish(nextTrack.replacingPlaybackState(with: .paused))
        precondition(pauseQualityManager.quality == nil && pauseQualityManager.unavailableReason == .paused)
        pauseMediaProvider.publish(nextTrack)
        await pauseQualityManager.refresh()
        pauseMediaProvider.publish(nextTrack.replacingPlaybackState(with: .paused))
        precondition(pauseQualityManager.unavailableReason == .noPlaybackEvidence)

        await backgroundQualityManager.stopMonitoring()
        await pauseQualityManager.stopMonitoring()

        let probe = QualityProbe(value: losslessQuality)
        let feed = HarnessMediaProvider()
        let player = NowPlayingManager(provider: feed)
        let options = AppSettings(transientDisplayMode: .title, audioQualityRecognitionEnabled: true)
        var authorized = false
        let detector = AudioQualityManager(mediaManager: player, settings: options, provider: probe,
                                           isAccessibilityTrusted: { authorized })
        feed.publish(mediaInfo)
        await detector.refresh()
        precondition(detector.unavailableReason == .accessibilityPermissionRequired)
        let deniedCalls = await probe.calls
        precondition(deniedCalls == 0)
        authorized = true
        await detector.refresh()
        try? await Task.sleep(for: .milliseconds(800))
        let afterRetry = await probe.calls
        precondition(afterRetry == 2 && detector.quality == losslessQuality)
        try? await Task.sleep(for: .milliseconds(1100))
        let afterSuccess = await probe.calls
        precondition(afterSuccess == 3)
        feed.publish(mediaInfo.replacingPlaybackState(with: .paused))
        await detector.refresh()
        precondition(detector.quality == losslessQuality)
        feed.publish(MediaInfo(id: "spotify:test", title: "Test", artist: nil, album: nil,
                               application: .spotify, playbackState: .playing))
        await detector.refresh()
        precondition(detector.quality == nil && detector.unavailableReason == .unsupportedSource)
        let inactiveCalls = await probe.calls
        precondition(inactiveCalls == 3)
        feed.publish(nextTrack)
        await probe.waitForScan()
        feed.publish(mediaInfo)
        await probe.release()
        try? await Task.sleep(for: .milliseconds(100))
        precondition(detector.quality == nil)
        await detector.stopMonitoring()
        let eventSource = EventQualityProvider(value: losslessQuality)
        let eventFeed = HarnessMediaProvider()
        let eventMedia = NowPlayingManager(provider: eventFeed)
        let eventDomain = "ImaotoBar.quality-tests." + UUID().uuidString
        let eventDefaults = UserDefaults(suiteName: eventDomain)!
        eventDefaults.set(true, forKey: "audioQualityRecognitionEnabled")
        defer { eventDefaults.removePersistentDomain(forName: eventDomain) }
        let eventSettings = AppSettings(defaults: eventDefaults)
        let eventManager = AudioQualityManager(mediaManager: eventMedia, settings: eventSettings,
                                              provider: eventSource, isAccessibilityTrusted: { true })
        eventFeed.publish(mediaInfo)
        await eventManager.refresh()
        await eventSource.signal()
        try? await Task.sleep(for: .milliseconds(350))
        let eventCalls = await eventSource.calls
        precondition(eventCalls == 2, "window event burst was not merged")
        eventSettings.audioQualityRecognitionEnabled = false
        await eventManager.refresh()
        await eventSource.signal()
        try? await Task.sleep(for: .milliseconds(350))
        let disabledCalls = await eventSource.calls
        let observing = await eventSource.observing
        precondition(disabledCalls == 2 && !observing)
        eventSettings.audioQualityRecognitionEnabled = true
        await eventManager.refresh()
        let afterEnable = await eventSource.calls
        precondition(afterEnable == 3)
        NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.willSleepNotification, object: nil)
        try? await Task.sleep(for: .milliseconds(100))
        await eventSource.signal()
        try? await Task.sleep(for: .milliseconds(250))
        let whileAsleep = await eventSource.calls
        precondition(whileAsleep == 3)
        NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.didWakeNotification, object: nil)
        try? await Task.sleep(for: .milliseconds(150))
        let afterWake = await eventSource.calls
        precondition(afterWake == 4)
        await eventManager.stopMonitoring()
        print("PASS: quality permissions, retry, pause, stale scan, merged window events, disable, sleep and wake")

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

private actor SequenceAudioQualityProvider: AudioQualityProvider {
    let identifier = "sequence-harness"
    private var results: [AudioQualityProviderResult]

    init(results: [AudioQualityProviderResult]) {
        self.results = results
    }

    func currentQuality(for mediaInfo: MediaInfo) async -> AudioQualityProviderResult {
        guard !results.isEmpty else { return .unavailable(.providerUnavailable) }
        return results.removeFirst()
    }
}

@MainActor
private final class HarnessMediaProvider: MediaProvider {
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

private actor QualityProbe: AudioQualityProvider {
    let identifier = "test"
    let value: VerifiedAudioQuality
    private(set) var calls = 0
    private var pending: CheckedContinuation<Void, Never>?
    init(value: VerifiedAudioQuality) { self.value = value }

    func currentQuality(for mediaInfo: MediaInfo) async -> AudioQualityProviderResult {
        calls += 1
        if calls == 4 {
            await withCheckedContinuation { pending = $0 }
            return .verified(value)
        }
        return (2...3).contains(calls) ? .verified(value) : .unavailable(.providerUnavailable)
    }

    func waitForScan() async {
        let limit = ContinuousClock.now + .seconds(2)
        while pending == nil {
            precondition(ContinuousClock.now < limit)
            await Task.yield()
        }
    }

    func release() {
        pending?.resume()
        pending = nil
    }
}

private actor EventQualityProvider: AudioQualityProvider {
    let identifier = "window-events-test"
    let value: VerifiedAudioQuality
    private var handler: (@Sendable () -> Void)?
    private(set) var calls = 0
    var observing: Bool { handler != nil }
    init(value: VerifiedAudioQuality) { self.value = value }
    func setChangeHandler(_ handler: (@Sendable () -> Void)?) { self.handler = handler }
    func stopMonitoring() { handler = nil }
    func currentQuality(for mediaInfo: MediaInfo) async -> AudioQualityProviderResult {
        calls += 1
        return .verified(value)
    }
    func signal() {
        for _ in 0..<12 { handler?() }
    }
}
