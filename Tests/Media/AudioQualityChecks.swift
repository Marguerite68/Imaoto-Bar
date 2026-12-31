import AppKit

extension MenuBarSizingHarness {
    static func checkAudioQuality(mediaInfo: MediaInfo, presentation: StatusBarPresentation) async {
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
