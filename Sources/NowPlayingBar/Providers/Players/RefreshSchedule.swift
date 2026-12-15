import Foundation

/// A separate deadline per player keeps an unresponsive source from setting the cadence for others.
struct RefreshSchedule {
    private(set) var media: MediaInfo?
    private(set) var failures = 0
    private(set) var deadline: ContinuousClock.Instant = .now

    private var hasSample = false
    private var verifiedUntil: ContinuousClock.Instant?
    private var signalled = false

    mutating func signal() {
        signalled = true
        deadline = .now
    }

    mutating func success(_ info: MediaInfo?, at now: ContinuousClock.Instant = .now) {
        // Trust hints only after observing an actual transition. A missed change revokes trust.
        if hasSample && (media?.id != info?.id || media?.playbackState != info?.playbackState) {
            verifiedUntil = signalled ? now + .seconds(600) : nil
        }
        hasSample = true
        signalled = false
        failures = 0
        media = info
        if let verifiedUntil, verifiedUntil > now {
            let interval: Duration = info?.playbackState == .playing ? .seconds(10) : .seconds(15)
            deadline = min(verifiedUntil, now + interval)
            return
        }
        switch info?.playbackState {
        case .playing: deadline = now + .seconds(1)
        case .paused: deadline = now + .seconds(3)
        default: deadline = now + .seconds(5)
        }
    }

    mutating func failed(_ error: Error, at now: ContinuousClock.Instant = .now) {
        hasSample = false
        signalled = false
        verifiedUntil = nil
        media = nil
        failures = min(5, failures + 1)
        let delay = (error as? MediaReadError) == .permissionDenied ? 60 : 1 << failures
        deadline = now + .seconds(delay)
    }
}
