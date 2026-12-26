import Foundation

@MainActor
final class NowPlayingManager: ObservableObject {
    @Published private(set) var mediaInfo: MediaInfo?
    @Published private(set) var scrollResetID = UUID()

    @Published private(set) var issues: [MediaSource: MediaIssue] = [:]
    private let provider: any MediaProvider

    @Published private(set) var favoriteFeedback: String?
    @Published private(set) var favoritePulse = 0
    @Published private(set) var savingFavorite = false
    private var feedbackTask: Task<Void, Never>?
    private var writeTask: Task<Void, Never>?
    private let writeFavorite: (MediaInfo, Bool) async throws -> Bool

    init(provider: any MediaProvider,
         writeFavorite: @escaping (MediaInfo, Bool) async throws -> Bool = { track, desired in
             let key = String(track.id.dropFirst(track.application.rawValue.count + 1))
             let result = try await AppleScriptRunner.run("SetFavorite", arguments: [key, String(desired), track.title])
             return Bool(result) == desired
         }) {
        self.writeFavorite = writeFavorite
        self.provider = provider
        provider.onMediaChanged = { [weak self] mediaInfo in
            self?.receive(mediaInfo)
        }
        provider.onIssuesChanged = { [weak self] issues in
            if self?.issues != issues { self?.issues = issues }
        }
        provider.startMonitoring()
    }

    func stopMonitoring() {
        writeTask?.cancel()
        feedbackTask?.cancel()
        provider.stopMonitoring()
    }

    func toggleFavorite() {
        guard let track = mediaInfo, track.application == .appleMusic,
              let previous = track.isFavorite, !savingFavorite else { return }
        savingFavorite = true
        writeTask = Task { [weak self, writeFavorite] in
            let confirmed = (try? await writeFavorite(track, !previous)) == true
            guard let self, !Task.isCancelled else { return }
            defer {
                self.savingFavorite = false
                self.provider.refreshAfterFavoriteChange()
            }
            guard self.mediaInfo?.id == track.id, self.mediaInfo?.title == track.title else { return }
            if confirmed {
                self.mediaInfo?.isFavorite = !previous
                if !previous { self.favoritePulse += 1 }
            }
            self.feedbackTask?.cancel()
            self.favoriteFeedback = confirmed ? (previous ? "star" : "star.fill") : "exclamationmark.circle"
            self.feedbackTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(1200))
                if !Task.isCancelled { self?.favoriteFeedback = nil }
            }
        }
    }

    func resetScrolling() {
        scrollResetID = UUID()
    }

    private func receive(_ newMediaInfo: MediaInfo?) {
        guard mediaInfo != newMediaInfo else { return }

        let didChangeTrack = mediaInfo?.id != newMediaInfo?.id
            || mediaInfo?.menuBarText != newMediaInfo?.menuBarText
        mediaInfo = newMediaInfo

        if didChangeTrack {
            feedbackTask?.cancel()
            favoriteFeedback = nil
            scrollResetID = UUID()
        }
    }
}
