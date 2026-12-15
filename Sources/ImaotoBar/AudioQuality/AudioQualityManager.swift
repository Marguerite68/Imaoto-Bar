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
    private var retries = 0
    private static let retryDelays: [Duration] = [.milliseconds(500), .milliseconds(1500), .seconds(3)]
    private var cancellables = Set<AnyCancellable>()
    private var verifiedMediaID: String?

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
            .removeDuplicates { $0?.id == $1?.id && $0?.playbackState == $1?.playbackState }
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
        if !enabled || media?.id != verifiedMediaID {
            clearQuality()
        }
        let releaseWindow = !enabled || media?.application != .appleMusic
        let inactive = !enabled || sleeping || media?.application != .appleMusic || media?.playbackState != .playing
        if inactive {
            setReason(enabled && media?.application == .spotify ? .unsupportedSource : .noCurrentMedia)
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
        let result = await provider.currentQuality(for: media)
        guard !Task.isCancelled, !stopped, !sleeping, settings.audioQualityRecognitionEnabled,
              mediaManager?.mediaInfo?.id == media.id else { return }
        switch result {
        case .verified(let value):
            verifiedMediaID = media.id
            if quality != value { quality = value }
            setReason(.noCurrentMedia)
            retries = 0
            schedule(after: .seconds(30))
        case .unavailable(let reason):
            if reason != .providerUnavailable && reason != .noCurrentMedia { clearQuality() }
            setReason(reason)
            if reason == .accessibilityPermissionRequired {
                schedule(after: .seconds(5))
            } else if retries < Self.retryDelays.count {
                schedule(after: Self.retryDelays[retries])
                retries += 1
            } else {
                schedule(after: .seconds(30))
            }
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
        verifiedMediaID = nil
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
