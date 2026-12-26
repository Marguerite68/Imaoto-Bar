import Foundation

final class AppleMusicProvider: PlayerProvider {
    let playbackNotification: Notification.Name? = Notification.Name("com.apple.Music.playerInfo")
    let source = MediaSource.appleMusic
    private let directory: URL
    private let run: ([String]) async throws -> String
    private var current: MediaInfo?
    private var failures = 0
    private var retryAt = ContinuousClock.now

    init(directory: URL? = nil,
         run: @escaping ([String]) async throws -> String = { try await AppleScriptRunner.run("ReadMusic", arguments: $0) }) {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
        self.directory = directory ?? (caches ?? FileManager.default.temporaryDirectory)
            .appendingPathComponent("ImaotoBar/Artwork", isDirectory: true)
        self.run = run
    }

    @MainActor func read() async throws -> MediaInfo? {
        // Alternate two files so a failed export never overwrites the current image.
        let name = current?.artworkURL?.lastPathComponent == "music-0" ? "music-1" : "music-0"
        let destination = directory.appendingPathComponent(name)
        let cacheValid = current?.artworkURL.map { FileManager.default.fileExists(atPath: $0.path) } ?? false
        let reuse = cacheValid || (current?.artworkURL == nil && .now < retryAt)
        let previousKey = reuse ? String((current?.id ?? "").dropFirst(source.rawValue.count + 1)) : ""
        if !FileManager.default.fileExists(atPath: directory.path) {
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }

        let output = try await run([destination.path, previousKey])
        try Task.checkCancellation()
        guard let info = try MediaInfo(scriptOutput: output, source: source) else {
            current = nil
            failures = 0
            return nil
        }
        let sameTrack = current?.id == info.id
        if !sameTrack { failures = 0 }
        if info.artworkURL == destination {
            failures = 0
            current = info
        } else if sameTrack && cacheValid {
            current = info.withArtwork(current?.artworkURL)
        } else {
            if !sameTrack || !reuse {
                failures = min(failures + 1, 4)
                retryAt = .now + .seconds([1, 3, 8, 60][failures - 1])
            }
            current = info.withArtwork(nil)
        }
        return current
    }
}

private extension MediaInfo {
    func withArtwork(_ url: URL?) -> MediaInfo {
        MediaInfo(id: id, title: title, artist: artist, album: album, artworkURL: url,
                  application: application, playbackState: playbackState, isFavorite: isFavorite)
    }
}
