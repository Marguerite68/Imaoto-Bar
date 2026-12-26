import AppKit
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
        try await checkFavorites()
        try await checkArtwork()
        try await checkSchedule()
        try await checkEvents()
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
            return ["appleMusic", "playing", id, "Title", "", "", path, "true"].joined(separator: "\u{1E}")
        }
        let first = try await player.read()
        for _ in 1..<240 {
            let next = try await player.read()
            precondition(next == first)
        }
        precondition(exports == 1 && first?.artworkURL != nil && first?.isFavorite == true)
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

private final class MockPlayer: PlayerProvider {
    let source: MediaSource
    let playbackNotification: Notification.Name? = Notification.Name(UUID().uuidString)
    var calls = 0
    var result: MediaInfo?
    var error: MediaReadError?
    var hold = false
    var pending: CheckedContinuation<Void, Never>?
    init(_ source: MediaSource) { self.source = source }
    @MainActor func read() async throws -> MediaInfo? {
        precondition(pending == nil, "overlapping reads")
        calls += 1
        let snapshot = result
        if hold {
            hold = false
            await withCheckedContinuation { pending = $0 }
        }
        if let error { throw error }
        return snapshot
    }

    func release() {
        pending?.resume()
        pending = nil
    }
}

@MainActor
private final class FavoriteFeed: MediaProvider {
    let identifier = "favorite-test"
    var onIssuesChanged: (([MediaSource: MediaIssue]) -> Void)?
    var onMediaChanged: ((MediaInfo?) -> Void)?
    func startMonitoring() {}
    func stopMonitoring() {}
}

extension MediaHarness {
    private static func checkFavorites() async throws {
        let feed = FavoriteFeed()
        var writes = [Bool]()
        var success = true
        let manager = NowPlayingManager(provider: feed) { track, desired in
            writes.append(desired)
            return success
        }
        let fields = ["appleMusic", "playing", "123", "Title", "", "", "", "false"]
        let media = try MediaInfo(scriptOutput: fields.joined(separator: "\u{1E}"), source: .appleMusic)!
        feed.onMediaChanged?(media)
        let scrollID = manager.scrollResetID
        manager.toggleFavorite()
        manager.toggleFavorite()
        try await waitUntil { !manager.savingFavorite }
        precondition(writes == [true] && manager.mediaInfo?.isFavorite == true && manager.favoritePulse == 1)
        manager.toggleFavorite()
        try await waitUntil { !manager.savingFavorite }
        precondition(writes == [true, false] && manager.mediaInfo?.isFavorite == false && manager.favoritePulse == 1)
        precondition(scrollID == manager.scrollResetID)
        success = false
        manager.toggleFavorite()
        try await waitUntil { !manager.savingFavorite }
        precondition(manager.favoriteFeedback == "exclamationmark.circle" && manager.mediaInfo?.isFavorite == false)
        success = true
        manager.toggleFavorite()
        feed.onMediaChanged?(track(.spotify, .playing))
        try await waitUntil { !manager.savingFavorite }
        manager.toggleFavorite()
        precondition(manager.favoriteFeedback == nil && manager.mediaInfo?.isFavorite == nil && writes.count == 4)
        feed.onMediaChanged?(track(.appleMusic, .playing))
        manager.toggleFavorite()
        precondition(!manager.savingFavorite)
        print("PASS: favorite state, rapid clicks, add-only pulse, failure and changed source")
    }

    private static func waitUntil(_ condition: () -> Bool) async throws {
        let limit = ContinuousClock.now + .seconds(2)
        while !condition() {
            precondition(ContinuousClock.now < limit, "condition timed out")
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    static func checkEvents() async throws {
        let music = MockPlayer(.appleMusic)
        let events: NotificationCenter = CommandLine.arguments.contains("--distributed")
            ? DistributedNotificationCenter.default() : NotificationCenter()
        let coordinator = MediaCoordinator(settings: AppSettings(transientDisplayMode: .title),
                                           providers: [music], workspace: nil, events: events) { _ in true }
        music.result = track(.appleMusic, .paused)
        var published: [MediaInfo?] = []
        coordinator.onMediaChanged = { published.append($0) }
        coordinator.startMonitoring()
        defer { coordinator.stopMonitoring() }
        try await waitUntil { published.count == 1 }
        music.result = track(.appleMusic, .playing)
        let start = ContinuousClock.now
        for _ in 0..<12 {
            if let distributed = events as? DistributedNotificationCenter {
                distributed.postNotificationName(music.playbackNotification!, object: nil, userInfo: nil, deliverImmediately: true)
            } else {
                events.post(name: music.playbackNotification!, object: nil)
            }
        }
        try await waitUntil { published.count == 2 }
        let elapsed = start.duration(to: .now)
        try await Task.sleep(for: .milliseconds(1100))
        precondition(music.calls == 2 && published.last! == music.result)
        print("PASS: 12 hints, one additional read, mock transition in \(elapsed)")

        var schedule = RefreshSchedule()
        let now = ContinuousClock.now
        schedule.success(track(.appleMusic, .paused), at: now)
        schedule.signal()
        schedule.success(music.result, at: now)
        var calls = 0
        while schedule.deadline <= now + .seconds(240) {
            calls += 1
            schedule.success(music.result, at: schedule.deadline)
        }
        precondition(calls == 24)
        schedule.success(track(.appleMusic, .paused), at: now + .seconds(250))
        precondition(schedule.deadline == now + .seconds(253))
        schedule.signal()
        schedule.success(music.result, at: now + .seconds(251))
        schedule.success(music.result, at: now + .seconds(851))
        precondition(schedule.deadline == now + .seconds(852))
        print("PASS: 24 scheduled checks in 240 simulated seconds, fallback on missed event or expiry")
    }

    static func checkSchedule() async throws {
        let now = ContinuousClock.now
        var schedule = RefreshSchedule()
        schedule.success(track(.appleMusic, .paused), at: now)
        precondition(schedule.deadline == now + .seconds(3))
        schedule.failed(MediaReadError.timeout, at: now)
        schedule.failed(MediaReadError.timeout, at: now)
        precondition(schedule.deadline == now + .seconds(4))
        schedule.failed(MediaReadError.permissionDenied, at: now)
        precondition(schedule.deadline == now + .seconds(60))

        let domain = "ImaotoBar.tests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: domain)!
        defer { defaults.removePersistentDomain(forName: domain) }
        let settings = AppSettings(defaults: defaults)
        let music = MockPlayer(.appleMusic)
        let spotify = MockPlayer(.spotify)
        let center = NotificationCenter()
        var running = false
        var checks = 0
        let coordinator = MediaCoordinator(settings: settings, providers: [music, spotify],
                                            workspace: center) { _ in
            checks += 1
            return running
        }
        var published: [MediaInfo?] = []
        coordinator.onMediaChanged = { published.append($0) }
        coordinator.startMonitoring()
        defer { coordinator.stopMonitoring() }
        try await waitUntil { checks == 2 }
        try await Task.sleep(for: .milliseconds(1150))
        precondition(checks == 2 && music.calls == 0 && spotify.calls == 0)
        running = true
        music.result = track(.appleMusic, .playing)
        spotify.result = track(.spotify, .playing)
        music.hold = true
        coordinator.resync()
        try await waitUntil { music.pending != nil }
        for _ in 0..<25 { coordinator.resync() }
        music.result = track(.appleMusic, .paused)
        music.release()
        try await waitUntil { published.count == 1 }
        precondition(music.calls == 2 && published == [spotify.result])
        music.result = track(.appleMusic, .playing)
        coordinator.resync()
        try await waitUntil { published.count == 2 }
        settings.mediaSourcePriority = [.spotify, .appleMusic]
        try await waitUntil { published.count == 3 }
        precondition(published.last! == spotify.result)
        var issues: [MediaSource: MediaIssue] = [:]
        coordinator.onIssuesChanged = { issues = $0 }
        spotify.error = .timeout
        coordinator.resync()
        try await waitUntil { published.count == 4 }
        precondition(published.last! == music.result)
        precondition(issues[.spotify] == .timeout)
        spotify.error = .permissionDenied
        coordinator.resync()
        try await waitUntil { issues[.spotify] == .permission }
        spotify.error = nil
        spotify.result = nil
        coordinator.resync()
        try await waitUntil { issues.isEmpty }
        music.error = .timeout
        coordinator.resync()
        try await waitUntil { issues[.appleMusic] == .timeout }
        precondition(published.count == 4 && published.last! == music.result)
        center.post(name: NSWorkspace.willSleepNotification, object: nil)
        let beforeSleep = checks
        try await Task.sleep(for: .milliseconds(1150))
        precondition(checks == beforeSleep)
        running = false
        center.post(name: NSWorkspace.didWakeNotification, object: nil)
        try await waitUntil { published.count == 5 }
        precondition(published.last! == nil)
        print("PASS: idle/sleep, wake, retry, priority, fallback, stale results and coalesced refreshes")
    }
}
