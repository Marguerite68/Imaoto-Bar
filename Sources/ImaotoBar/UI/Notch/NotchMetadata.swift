import SwiftUI

struct NotchMetadata: View {
    let language: AppLanguage
    let media: MediaInfo
    let recognitionEnabled: Bool
    let quality: VerifiedAudioQuality?
    let unavailableReason: AudioQualityUnavailableReason

    private var qualityState: AudioQualityDetailsState {
        AudioQualityDetailsState(
            recognitionEnabled: recognitionEnabled,
            quality: media.application == .appleMusic ? quality : nil,
            unavailableReason: media.application == .appleMusic ? unavailableReason : .unsupportedSource
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(media.title)
                .font(.system(size: 17, weight: .semibold))
                .lineLimit(2)
                .layoutPriority(1)
            Text(media.artist ?? L10n.text(.unknownArtist, language: language))
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.white.opacity(0.86))
            if let album = media.album, !album.isEmpty {
                Text(album)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            Text(media.application.displayName + " · " + media.playbackState.displayName(language: language))
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.top, 3)
            QualityDetailsRow(state: qualityState, inNotch: true, language: language)
        }
        .lineLimit(1)
        .truncationMode(.tail)
    }
}
