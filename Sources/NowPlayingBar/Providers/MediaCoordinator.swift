import AppKit
import Foundation
import OSLog

@MainActor
final class MediaCoordinator: MediaProvider {
    let identifier = "system-script-providers"
    var onMediaChanged: ((MediaInfo?) -> Void)?

    private let logger = Logger(subsystem: "com.marguerite.imaotobar", category: "NowPlaying")
    private let pollInterval = Duration.seconds(1)
    private var monitoringTask: Task<Void, Never>?
    private var lastPublishedMedia: MediaInfo?
    private let settings: AppSettings

    private let players: [MediaSource: any PlayerProvider]

    init(settings: AppSettings, providers: [any PlayerProvider] = [AppleMusicProvider(), SpotifyProvider()]) {
        self.settings = settings
        self.players = Dictionary(uniqueKeysWithValues: providers.map { ($0.source, $0) })
    }

    func currentMedia() async -> MediaInfo? {
        await Self.select(settings.mediaSourcePriority) { id in
            guard let source = self.players[id],
                  self.isApplicationRunning(id.bundleIdentifier) else { return nil }
            do {
                return try await source.read()
            } catch {
                self.logger.error("Failed to read \(id.bundleIdentifier, privacy: .public): \(error.localizedDescription, privacy: .public)")
                return nil
            }
        }
    }

    static func select(_ order: [MediaSource], read: (MediaSource) async -> MediaInfo?) async -> MediaInfo? {
        var pausedCandidate: MediaInfo?
        for id in order {
            guard let info = await read(id) else { continue }
            if info.playbackState == .playing { return info }
            if pausedCandidate == nil { pausedCandidate = info }
        }
        return pausedCandidate
    }

    func startMonitoring() {
        guard monitoringTask == nil else { return }

        monitoringTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                let mediaInfo = await self.currentMedia()
                self.publishIfChanged(mediaInfo)

                do {
                    try await Task.sleep(for: self.pollInterval)
                } catch {
                    return
                }
            }
        }
    }

    func stopMonitoring() {
        monitoringTask?.cancel()
        monitoringTask = nil
    }

    private func isApplicationRunning(_ bundleIdentifier: String) -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).isEmpty
    }

    private func publishIfChanged(_ mediaInfo: MediaInfo?) {
        guard mediaInfo != lastPublishedMedia else { return }
        lastPublishedMedia = mediaInfo
        onMediaChanged?(mediaInfo)
    }
}
