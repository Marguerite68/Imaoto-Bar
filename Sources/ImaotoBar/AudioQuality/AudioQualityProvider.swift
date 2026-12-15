import Foundation

protocol AudioQualityProvider: Sendable {
    var identifier: String { get }

    func currentQuality(for mediaInfo: MediaInfo) async -> AudioQualityProviderResult
    func setChangeHandler(_ handler: (@Sendable () -> Void)?) async
    func stopMonitoring() async
}

extension AudioQualityProvider {
    func setChangeHandler(_ handler: (@Sendable () -> Void)?) async {}
    func stopMonitoring() async {}
}

enum AudioQualityProviderResult: Equatable, Sendable {
    case verified(VerifiedAudioQuality)
    case unavailable(AudioQualityUnavailableReason)
}
