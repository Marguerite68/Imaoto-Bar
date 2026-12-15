import Foundation

protocol PlayerProvider {
    var source: MediaSource { get }
    var playbackNotification: Notification.Name? { get }
    @MainActor func read() async throws -> MediaInfo?
}

extension PlayerProvider {
    var playbackNotification: Notification.Name? { nil }
}
