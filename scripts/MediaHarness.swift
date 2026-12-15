import Foundation

@main @MainActor
struct MediaHarness {
    static func track(_ source: MediaSource, _ state: PlaybackState) -> MediaInfo {
        MediaInfo(id: source.rawValue, title: "曲目", artist: nil, album: nil,
                  application: source == .appleMusic ? .appleMusic : .spotify, playbackState: state)
    }

    static func main() async throws {
        precondition(MediaSource.normalizedPriority(from: ["spotify", "invalid", "spotify"]) == [.spotify, .appleMusic])
        for order: [MediaSource] in [[.appleMusic, .spotify], [.spotify, .appleMusic]] {
            for first: PlaybackState? in [nil, .playing, .paused] {
                for second: PlaybackState? in [nil, .playing, .paused] {
                    let a = first.map { track(order[0], $0) }
                    let b = second.map { track(order[1], $0) }
                    let result = await SystemNowPlayingProvider.select(order) { $0 == order[0] ? a : b }
                    let expected = first == .playing ? a : second == .playing ? b : a ?? b
                    precondition(result == expected)
                }
            }
        }
        print("PASS: saved priority normalization and 18 source combinations")
    }
}
