import SwiftUI

struct NotchMetadata: View {
    @ObservedObject var manager: NowPlayingManager
    let active: Bool
    let speed: Double
    let language: AppLanguage
    let media: MediaInfo
    @ObservedObject var settings: AppSettings

    private var recognitionEnabled: Bool { settings.showsQualityDetails(for: media.application) }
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
            TrackHeading(manager: manager, media: media, language: language,
                         inNotch: true, active: active, speed: speed)
            Text(media.album ?? "")
                .font(.system(size: 12))
                .frame(height: 15)
                .foregroundStyle(.secondary)
            Text(media.application.displayName + " · " + media.playbackState.displayName(language: language))
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.top, 3)
            if recognitionEnabled {
                QualityDetailsRow(state: qualityState, inNotch: true, language: language, hideUnsupportedDetails: {
                    settings.hideUnsupportedQualityDetails = true
                })
                    .frame(height: 22)
            }
        }
        .lineLimit(1)
        .truncationMode(.tail)
    }
}
