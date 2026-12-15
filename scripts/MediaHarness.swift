import Foundation

@main @MainActor
struct MediaHarness {
    static func track(_ source: MediaSource, _ state: PlaybackState) -> MediaInfo {
        MediaInfo(id: source.rawValue, title: "曲目", artist: nil, album: nil,
                  application: source, playbackState: state)
    }

    static func main() async throws {
        precondition(MediaSource.normalizedPriority(from: ["spotify", "invalid", "spotify"]) == [.spotify, .appleMusic])
        for order: [MediaSource] in [[.appleMusic, .spotify], [.spotify, .appleMusic]] {
            for first: PlaybackState? in [nil, .playing, .paused] {
                for second: PlaybackState? in [nil, .playing, .paused] {
                    let a = first.map { track(order[0], $0) }
                    let b = second.map { track(order[1], $0) }
                    let result = await MediaCoordinator.select(order) { $0 == order[0] ? a : b }
                    let expected = first == .playing ? a : second == .playing ? b : a ?? b
                    precondition(result == expected)
                }
            }
        }
        let line = ["spotify", "paused", "", "Song", "Artist", "", "https://example.org/a"].joined(separator: "\u{1E}")
        let parsed = try MediaInfo(scriptOutput: line, source: .spotify)
        precondition(parsed?.id == "spotify:Song|Artist|" && parsed?.artworkURL?.scheme == "https")
        do {
            _ = try MediaInfo(scriptOutput: line, source: .appleMusic)
            preconditionFailure("wrong source accepted")
        } catch MediaReadError.invalidResponse {}
        let output = try await AppleScriptRunner.execute(["-e", "return 42"])
        precondition(output == "42")
        do {
            _ = try await AppleScriptRunner.execute(["-e", "delay 5"], timeout: .milliseconds(100))
            preconditionFailure("missing timeout")
        } catch MediaReadError.timeout {}
        let pending = Task { try await AppleScriptRunner.execute(["-e", "delay 5"]) }
        try await Task.sleep(for: .milliseconds(100))
        pending.cancel()
        do {
            _ = try await pending.value
            preconditionFailure("missing cancellation")
        } catch is CancellationError {}
        print("PASS: parsing, osascript result, timeout and cancellation")
        print("PASS: saved priority normalization and 18 source combinations")
    }
}
