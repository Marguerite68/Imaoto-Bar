import Foundation

struct SpotifyProvider: PlayerProvider {
    let playbackNotification: Notification.Name? = Notification.Name("com.spotify.client.PlaybackStateChanged")
    let source = MediaSource.spotify

    func read() async throws -> MediaInfo? {
        let output = try await AppleScriptRunner.run("ReadSpotify")
        return try MediaInfo(scriptOutput: output, source: source)
    }
}
