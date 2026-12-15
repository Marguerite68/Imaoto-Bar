import Foundation

struct AppleMusicProvider: PlayerProvider {
    let source = MediaSource.appleMusic

    func read() async throws -> MediaInfo? {
        let url = ArtworkCache.musicArtworkURL
        ArtworkCache.removeArtwork(at: url)
        let output = try await AppleScriptRunner.run("ReadMusic", arguments: [url.path])
        return try MediaInfo(scriptOutput: output, source: source)
    }
}

private enum ArtworkCache {
    static var musicArtworkURL: URL {
        let baseDirectory = FileManager.default.urls(
            for: .cachesDirectory,
            in: .userDomainMask
        ).first ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        let artworkDirectory = baseDirectory.appendingPathComponent(
            "ImaotoBar/Artwork",
            isDirectory: true
        )
        try? FileManager.default.createDirectory(
            at: artworkDirectory,
            withIntermediateDirectories: true
        )
        return artworkDirectory.appendingPathComponent("apple-music-current-artwork")
    }

    static func removeArtwork(at url: URL) {
        try? FileManager.default.removeItem(at: url)
    }
}
