import Foundation

enum AudioQualityTier: String, Hashable, Sendable {
    case lossless
    case hiResLossless
    case dolbyAtmos

    var displayName: String { displayName(language: .current) }

    func displayName(language: AppLanguage) -> String {
        switch self {
        case .lossless: L10n.text(.lossless, language: language)
        case .hiResLossless: L10n.text(.hiResLossless, language: language)
        case .dolbyAtmos: L10n.text(.dolbyAtmos, language: language)
        }
    }

    var badgeText: String {
        switch self {
        case .lossless: "LOSSLESS"
        case .hiResLossless: "HI-RES"
        case .dolbyAtmos: "ATMOS"
        }
    }

    var badgeWidth: CGFloat {
        switch self {
        case .lossless: 47
        case .hiResLossless: 45
        case .dolbyAtmos: 83
        }
    }

    var appleMusicAssetName: String {
        switch self {
        case .lossless: "audioBadgeLosslessTemplate"
        case .hiResLossless: "audioBadgeHi-ResLosslessTemplate"
        case .dolbyAtmos: "audioBadgeDolbyAtmosTemplate"
        }
    }
}

struct VerifiedAudioQuality: Equatable, Sendable {
    let tier: AudioQualityTier
    let sampleRate: Int?
    let bitDepth: Int?
    let bitRate: Int?
    let evidenceDescription: String
    let providerIdentifier: String
}

enum AudioQualityUnavailableReason: Equatable, Sendable {
    case accessibilityPermissionRequired
    case paused
    case noCurrentMedia
    case unsupportedSource
    case noPlaybackEvidence
    case providerUnavailable

    var explanation: String { explanation(language: .current) }

    func explanation(language: AppLanguage) -> String {
        switch self {
        case .accessibilityPermissionRequired:
            L10n.text(.accessibilityPermissionExplanation, language: language)
        case .paused:
            L10n.text(.pausedQualityExplanation, language: language)
        case .noCurrentMedia:
            L10n.text(.noCurrentMediaExplanation, language: language)
        case .unsupportedSource:
            L10n.text(.unsupportedSourceExplanation, language: language)
        case .noPlaybackEvidence:
            L10n.text(.noPlaybackEvidenceExplanation, language: language)
        case .providerUnavailable:
            L10n.text(.providerUnavailableExplanation, language: language)
        }
    }
}

enum AudioQualityDetailsState: Equatable, Sendable {
    case hidden
    case verified(VerifiedAudioQuality)
    case unavailable(AudioQualityUnavailableReason)

    init(
        recognitionEnabled: Bool,
        quality: VerifiedAudioQuality?,
        unavailableReason: AudioQualityUnavailableReason
    ) {
        guard recognitionEnabled else {
            self = .hidden
            return
        }
        if let quality {
            self = .verified(quality)
        } else {
            self = .unavailable(unavailableReason)
        }
    }
}
