import Foundation

/// A separate deadline per player keeps an unresponsive source from setting the cadence for others.
struct RefreshSchedule {
    private(set) var media: MediaInfo?
    private(set) var failures = 0
    private(set) var deadline: ContinuousClock.Instant = .now

    mutating func success(_ info: MediaInfo?, at now: ContinuousClock.Instant = .now) {
        failures = 0
        media = info
        switch info?.playbackState {
        case .playing: deadline = now + .seconds(1)
        case .paused: deadline = now + .seconds(3)
        default: deadline = now + .seconds(5)
        }
    }

    mutating func failed(_ error: Error, at now: ContinuousClock.Instant = .now) {
        media = nil
        failures = min(5, failures + 1)
        let delay = (error as? MediaReadError) == .permissionDenied ? 60 : 1 << failures
        deadline = now + .seconds(delay)
    }
}
