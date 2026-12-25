import ApplicationServices
import Combine
import AppKit

@MainActor
final class AudioQualityManager: ObservableObject {
    @Published private(set) var quality: VerifiedAudioQuality?
    @Published private(set) var unavailableReason: AudioQualityUnavailableReason = .noCurrentMedia

    private let provider: any AudioQualityProvider
    private let isAccessibilityTrusted: () -> Bool
    private let settings: AppSettings
    private weak var mediaManager: NowPlayingManager?
    private var work: Task<Void, Never>?
    private var eventTask: Task<Void, Never>?
    private var timer: Task<Void, Never>?
    private var sleeping = false
    private var stopped = false
    private var monitoredID: String?
    private var trackStart: ContinuousClock.Instant?
    private var retries = 0
    private static let retryDelays: [Duration] = [.milliseconds(500), .milliseconds(1500), .seconds(3)]
    private var cancellables = Set<AnyCancellable>()
    private var consecutiveMissingBadges = 0
    // A nil reading value represents Music's inferred high-quality (no badge) state.
    private var lastReading: (id: String, value: VerifiedAudioQuality?)?
    private var mediaLostAt: ContinuousClock.Instant?

    init(
        mediaManager: NowPlayingManager,
        settings: AppSettings,
        provider: any AudioQualityProvider,
        isAccessibilityTrusted: @escaping () -> Bool = { AXIsProcessTrusted() }
    ) {
        self.mediaManager = mediaManager
        self.settings = settings
        self.provider = provider
        self.isAccessibilityTrusted = isAccessibilityTrusted

        settings.$audioQualityRecognitionEnabled.removeDuplicates()
            .sink { [weak self] enabled in
                guard let self else { return }
                self.restart(enabled: enabled, media: self.mediaManager?.mediaInfo)
            }.store(in: &cancellables)

        mediaManager.$mediaInfo
            .removeDuplicates { $0?.id == $1?.id && $0?.application == $1?.application && $0?.playbackState == $1?.playbackState }
            .dropFirst()
            .sink { [weak self] media in
                guard let self, self.settings.audioQualityRecognitionEnabled else { return }
                self.restart(enabled: true, media: media)
            }.store(in: &cancellables)

        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification] {
            workspace.publisher(for: name).receive(on: DispatchQueue.main)
                .sink { [weak self] _ in
                    guard let self else { return }
                    self.sleeping = name == NSWorkspace.willSleepNotification
                    self.restart(enabled: self.settings.audioQualityRecognitionEnabled, media: self.mediaManager?.mediaInfo)
                }.store(in: &cancellables)
        }
    }

    func setRecognitionEnabled(_ enabled: Bool, promptForPermission: Bool) {
        settings.audioQualityRecognitionEnabled = enabled
        if enabled,
           promptForPermission,
           !settings.didRequestAudioQualityAccessibility,
           !isAccessibilityTrusted() {
            settings.didRequestAudioQualityAccessibility = true
            let options = [
                kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true
            ] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(options)
        }
    }

    private func restart(enabled: Bool, media: MediaInfo?) {
        guard !stopped else { return }
        eventTask?.cancel()
        eventTask = nil
        timer?.cancel()
        timer = nil
        retries = 0
        // Hide the badge across a missing media snapshot. Only restore it for
        // the same Music track after a brief interruption.
        if enabled && media == nil {
            if mediaLostAt == nil { mediaLostAt = .now }
            if quality != nil { quality = nil }
        } else {
            let expired = mediaLostAt.map { $0.duration(to: .now) > .seconds(5) } ?? false
            if !enabled || media?.application != .appleMusic || media?.id != lastReading?.id || expired {
                clearQuality()
            } else if mediaLostAt != nil {
                quality = lastReading?.value
            }
            mediaLostAt = nil
        }
        let releaseWindow = !enabled || media?.application != .appleMusic
        let inactive = !enabled || sleeping || media?.application != .appleMusic || media?.playbackState != .playing
        // Music may publish the new track before its playback badge changes.
        // Keep the original deadlines across window events and manual refreshes.
        if inactive || monitoredID != media?.id {
            consecutiveMissingBadges = 0
            monitoredID = inactive ? nil : media?.id
            trackStart = inactive ? nil : .now
        }
        if enabled, media?.application == .appleMusic, media?.playbackState == .paused {
            if quality == nil { setReason(lastReading == nil ? .paused : .noPlaybackEvidence) }
        } else if inactive {
            setReason(enabled && media?.application == .spotify ? .unsupportedSource : .noCurrentMedia)
        } else if unavailableReason == .paused {
            setReason(.providerUnavailable)
        }
        // A cancelled AX request may still be returning. Serialize cleanup and the next read.
        let prior = work
        prior?.cancel()
        work = Task { [weak self, provider] in
            await prior?.value
            guard !Task.isCancelled else { return }
            if inactive {
                await provider.setChangeHandler(nil)
                if releaseWindow { await provider.stopMonitoring() }
            } else {
                await self?.scan()
            }
        }
    }

    func refresh() async {
        restart(enabled: settings.audioQualityRecognitionEnabled, media: mediaManager?.mediaInfo)
        await work?.value
    }

    private func scan() async {
        guard !stopped, !sleeping, settings.audioQualityRecognitionEnabled,
              let media = mediaManager?.mediaInfo, media.application == .appleMusic,
              media.playbackState == .playing else { return }
        guard isAccessibilityTrusted() else {
            clearQuality()
            setReason(.accessibilityPermissionRequired)
            schedule(after: .seconds(5))
            return
        }
        await provider.setChangeHandler { [weak self] in
            Task { @MainActor [weak self] in self?.windowChanged() }
        }
        let scanStart = ContinuousClock.now
        let result = await provider.currentQuality(for: media)
        guard !Task.isCancelled, !stopped, !sleeping, settings.audioQualityRecognitionEnabled,
              mediaManager?.mediaInfo?.id == media.id else { return }
        switch result {
        case .verified(let value):
            consecutiveMissingBadges = 0
            lastReading = (media.id, value)
            if quality != value { quality = value }
            setReason(.noCurrentMedia)
            retries = 0
        case .unavailable(let reason):
            // Only repeated readable scans can downgrade a verified badge.
            consecutiveMissingBadges = reason == .noPlaybackEvidence ? consecutiveMissingBadges + 1 : 0
            if reason == .accessibilityPermissionRequired || reason == .unsupportedSource {
                clearQuality()
            } else if reason == .noPlaybackEvidence && (quality == nil || consecutiveMissingBadges >= 3) {
                lastReading = (media.id, nil)
                if quality != nil { quality = nil }
            }
            if lastReading != nil && quality == nil {
                setReason(.noPlaybackEvidence)
            } else {
                setReason(reason)
            }
            if reason == .accessibilityPermissionRequired {
                schedule(after: .seconds(5))
                return
            }
        }

        if let start = trackStart {
            if let deadline = Self.retryDelays.map({ start + $0 }).first(where: { $0 > scanStart }) {
                schedule(after: max(.zero, ContinuousClock.now.duration(to: deadline)))
                return
            }
            trackStart = nil
            if case .unavailable = result { retries = Self.retryDelays.count }
        }
        if case .unavailable = result, retries < Self.retryDelays.count {
            schedule(after: Self.retryDelays[retries])
            retries += 1
        } else {
            schedule(after: .seconds(30))
        }
    }

    private func windowChanged() {
        guard !stopped, !sleeping, settings.audioQualityRecognitionEnabled,
              mediaManager?.mediaInfo?.application == .appleMusic,
              mediaManager?.mediaInfo?.playbackState == .playing,
              eventTask == nil else { return }
        eventTask = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(150)) } catch { return }
            guard let self else { return }
            self.eventTask = nil
            await self.refresh()
        }
    }

    private func schedule(after delay: Duration) {
        timer = Task { [weak self] in
            do { try await Task.sleep(for: delay) } catch { return }
            guard let self, !Task.isCancelled else { return }
            self.work = Task { [weak self] in await self?.scan() }
        }
    }

    private func clearQuality() {
        lastReading = nil
        if quality != nil { quality = nil }
    }

    private func setReason(_ reason: AudioQualityUnavailableReason) {
        if unavailableReason != reason { unavailableReason = reason }
    }

    func stopMonitoring() async {
        stopped = true
        eventTask?.cancel()
        cancellables.removeAll()
        timer?.cancel()
        work?.cancel()
        await work?.value
        await provider.stopMonitoring()
    }
}
