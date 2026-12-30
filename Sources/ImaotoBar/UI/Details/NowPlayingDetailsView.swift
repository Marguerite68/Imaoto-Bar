import AppKit
import SwiftUI

struct NowPlayingDetailsView: View {
    @ObservedObject var manager: NowPlayingManager
    @ObservedObject var settings: AppSettings
    @ObservedObject var audioQualityManager: AudioQualityManager

    private var qualityState: AudioQualityDetailsState {
        AudioQualityDetailsState(
            recognitionEnabled: settings.showsQualityDetails(for: manager.mediaInfo?.application),
            quality: manager.mediaInfo?.application == .appleMusic ? audioQualityManager.quality : nil,
            unavailableReason: manager.mediaInfo?.application == .appleMusic ? audioQualityManager.unavailableReason : .unsupportedSource
        )
    }

    var body: some View {
        if let mediaInfo = manager.mediaInfo {
            let recognition = settings.showsQualityDetails(for: mediaInfo.application)
            HStack(alignment: .center, spacing: DetailsPanelLayout.metadataArtworkSpacing) {
                AlbumArtworkView(
                    media: mediaInfo,
                    size: DetailsPanelLayout.artworkSize(recognitionEnabled: recognition),
                    cornerRadius: DetailsPanelLayout.artworkRadius(recognitionEnabled: recognition)
                )

                VStack(alignment: .leading, spacing: 6) {
                    TrackHeading(manager: manager, media: mediaInfo, language: settings.language,
                                 inNotch: false, active: true, speed: settings.scrollingSpeed)
                    Text(mediaInfo.album ?? "")
                        .font(.caption)
                        .lineLimit(1)
                        .frame(height: 14)
                        .foregroundStyle(.secondary)
                    Text("\(mediaInfo.application.displayName) · \(mediaInfo.playbackState.displayName(language: settings.language))")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    if recognition {
                        QualityDetailsRow(state: qualityState, language: settings.language, hideUnsupportedDetails: {
                            settings.hideUnsupportedQualityDetails = true
                        })
                            .frame(height: 22)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(DetailsPanelLayout.padding)
            .frame(
                width: DetailsPanelLayout.mediaWidth,
                height: DetailsPanelLayout.height(recognitionEnabled: recognition),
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

extension AudioQualityUnavailableReason {
    func rowLabel(language: AppLanguage) -> String {
        switch self {
        case .unsupportedSource: explanation(language: language)
        case .noPlaybackEvidence: L10n.text(.highQuality, language: language)
        default: L10n.text(.noQualityInfo, language: language)
        }
    }

    var infoSymbol: String { self == .unsupportedSource ? "info.circle" : "questionmark.circle" }

    func infoLabel(language: AppLanguage) -> String {
        L10n.text(self == .unsupportedSource ? .doNotShowAgain : .whyNoQualityInfo, language: language)
    }
}

struct QualityDetailsRow: View {
    let state: AudioQualityDetailsState
    var inNotch = false
    var language: AppLanguage = .current
    var hideUnsupportedDetails: (() -> Void)? = nil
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
                Text(reason.rowLabel(language: language))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                if inNotch {
                    NotchInfoButton(reason: reason, language: language, hideUnsupportedDetails: hideUnsupportedDetails)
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
            Image(systemName: reason.infoSymbol)
                .font(.caption)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .accessibilityLabel(reason.infoLabel(language: language))
        .onChange(of: reason) { _, _ in showsQualityExplanation = false }
        .popover(isPresented: $showsQualityExplanation, arrowEdge: .bottom) {
            QualityExplanationView(reason: reason, language: language, hideUnsupportedDetails: {
                showsQualityExplanation = false
                hideUnsupportedDetails?()
            })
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
    var hideUnsupportedDetails: (() -> Void)? = nil

    private var title: String {
        reason == .noPlaybackEvidence ? L10n.text(.qualityInfoTitle, language: language) : L10n.text(.whyNoQualityInfo, language: language)
    }

    var body: some View {
        if reason == .unsupportedSource, let hideUnsupportedDetails {
            Button(action: hideUnsupportedDetails) {
                Text(L10n.text(.doNotShowAgain, language: language))
                    .fixedSize()
                    .frame(minWidth: 116)
            }
            .buttonStyle(.bordered)
            .controlSize(.regular)
            .padding(12)
            .fixedSize()
        } else {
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
