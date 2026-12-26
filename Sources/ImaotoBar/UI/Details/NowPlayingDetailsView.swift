import AppKit
import SwiftUI

struct NowPlayingDetailsView: View {
    @ObservedObject var manager: NowPlayingManager
    @ObservedObject var settings: AppSettings
    @ObservedObject var audioQualityManager: AudioQualityManager

    private var qualityState: AudioQualityDetailsState {
        AudioQualityDetailsState(
            recognitionEnabled: settings.audioQualityRecognitionEnabled,
            quality: audioQualityManager.quality,
            unavailableReason: audioQualityManager.unavailableReason
        )
    }

    private var mediaPanelWidth: CGFloat {
        DetailsPanelLayout.width(
            for: manager.mediaInfo,
            recognitionEnabled: settings.audioQualityRecognitionEnabled
        )
    }

    var body: some View {
        if let mediaInfo = manager.mediaInfo {
            HStack(alignment: .center, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(mediaInfo.title)
                        .font(.headline)
                        .lineLimit(2)
                    Text(mediaInfo.artist ?? L10n.text(.unknownArtist, language: settings.language))
                        .foregroundStyle(.secondary)
                    if let album = mediaInfo.album, !album.isEmpty {
                        Text(album)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Text("\(mediaInfo.application.displayName) · \(mediaInfo.playbackState.displayName(language: settings.language))")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    QualityDetailsRow(state: qualityState, language: settings.language)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                AlbumArtworkView(
                    mediaInfo: mediaInfo,
                    size: DetailsPanelLayout.artworkSize(
                        recognitionEnabled: settings.audioQualityRecognitionEnabled
                    )
                )
            }
            .padding(
                DetailsPanelLayout.padding(
                    recognitionEnabled: settings.audioQualityRecognitionEnabled
                )
            )
            .frame(
                width: mediaPanelWidth,
                height: DetailsPanelLayout.height(
                    recognitionEnabled: settings.audioQualityRecognitionEnabled
                ),
                alignment: .topLeading
            )
        } else {
            Text(DetailsPanelLayout.idleMessage)
                .foregroundStyle(.secondary)
                .frame(
                    width: DetailsPanelLayout.idleContentSize.width,
                    height: DetailsPanelLayout.idleContentSize.height,
                    alignment: .center
                )
        }
    }
}

struct QualityDetailsRow: View {
    let state: AudioQualityDetailsState
    var inNotch = false
    var language: AppLanguage = .current
    @State private var showsQualityExplanation = false

    var body: some View {
        switch state {
        case .hidden:
            EmptyView()
        case .verified(let quality):
            HStack(spacing: 6) {
                QualityBadgeView(tier: quality.tier, language: language)
                    .fixedSize()
                if let summary = quality.displaySummary {
                    Text(summary)
                        .font(.caption)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
            }
            .foregroundStyle(.secondary)
        case .unavailable(.paused):
            Text(AudioQualityUnavailableReason.paused.explanation(language: language))
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
        case .unavailable(let reason):
            HStack(spacing: 6) {
                Text(reason == .noPlaybackEvidence ? L10n.text(.highQuality, language: language) : L10n.text(.noQualityInfo, language: language))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if inNotch {
                    NotchInfoButton(reason: reason, language: language)
                        .frame(width: 24, height: 22)
                } else {
                    explanationButton(reason)
                }
            }
        }
    }

    private func explanationButton(_ reason: AudioQualityUnavailableReason) -> some View {
        Button {
            showsQualityExplanation.toggle()
        } label: {
            Image(systemName: "questionmark.circle")
                .font(.caption)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .accessibilityLabel(L10n.text(.whyNoQualityInfo, language: language))
        .popover(isPresented: $showsQualityExplanation, arrowEdge: .bottom) {
            QualityExplanationView(reason: reason, language: language)
        }
    }
}

extension VerifiedAudioQuality {
    var displaySummary: String? {
        var components: [String] = []
        if let bitDepth = bitDepth {
            components.append("\(bitDepth)-bit")
        }
        if let sampleRate = sampleRate {
            let value = Self.sampleRateFormatter.string(
                from: NSNumber(value: Double(sampleRate) / 1_000)
            ) ?? "\(Double(sampleRate) / 1_000)"
            components.append("\(value) kHz")
        }
        if let bitRate = bitRate {
            components.append("\(bitRate) kbps")
        }
        return components.isEmpty ? nil : components.joined(separator: " · ")
    }

    private static let sampleRateFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = 1
        return formatter
    }()
}

struct QualityBadgeView: View {
    let tier: AudioQualityTier
    var language: AppLanguage = .current

    var body: some View {
        Group {
            if let image = AudioQualityBadgeAsset.image(for: tier) {
                Image(nsImage: image)
                    .renderingMode(.template)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(width: tier.badgeWidth, height: 14)
            } else {
                Text(tier.badgeText)
                    .font(.system(size: 8, weight: .semibold))
                    .tracking(0.2)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 2)
                    .overlay {
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .stroke(.secondary, lineWidth: 1)
                    }
            }
        }
        .accessibilityLabel(tier.displayName(language: language))
    }
}

struct QualityExplanationView: View {
    let reason: AudioQualityUnavailableReason
    var language: AppLanguage = .current

    private var title: String {
        reason == .noPlaybackEvidence ? L10n.text(.qualityInfoTitle, language: language) : L10n.text(.whyNoQualityInfo, language: language)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.headline)
            Text(reason.explanation(language: language))
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if reason == .accessibilityPermissionRequired {
                Button(L10n.text(.openSystemSettings, language: language)) {
                    AccessibilitySettingsOpener.open()
                }
            }
        }
        .padding(14)
        .frame(width: 280, alignment: .leading)
    }
}

enum AccessibilitySettingsOpener {
    @MainActor
    static func open() {
        guard let url = URL(
            string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
        ) else { return }
        NSWorkspace.shared.open(url)
    }
}
