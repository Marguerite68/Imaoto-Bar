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
        try await checkArtwork()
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

    static func checkArtwork() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        var id = "A"
        var exports = 0
        let player = AppleMusicProvider(directory: directory) { args in
            var path = ""
            if args[1] != id {
                exports += 1
                if id != "missing" {
                    path = args[0]
                    try Data(id.utf8).write(to: URL(fileURLWithPath: path))
                }
            }
            return ["appleMusic", "playing", id, "Title", "", "", path].joined(separator: "\u{1E}")
        }
        let first = try await player.read()
        for _ in 1..<240 {
            let next = try await player.read()
            precondition(next == first)
        }
        precondition(exports == 1 && first?.artworkURL != nil)
        try FileManager.default.removeItem(at: first!.artworkURL!)
        let restored = try await player.read()
        precondition(exports == 2)
        id = "B"
        let b = try await player.read()
        precondition(exports == 3 && b?.artworkURL != restored?.artworkURL)
        id = "missing"
        let missing = try await player.read()
        _ = try await player.read()
        precondition(missing?.artworkURL == nil && exports == 4)
        print("PASS: 240 reads, one export, cache eviction, track switch and missing artwork backoff")
    }
}
