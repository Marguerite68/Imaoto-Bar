import SwiftUI

struct GeneralPreferencesView: View {
    let issues: [MediaSource: MediaIssue]
    @ObservedObject var settings: AppSettings
    @ObservedObject var launchAtLoginManager: LaunchAtLoginManager
    @ObservedObject var audioQualityManager: AudioQualityManager
    let applications: [MediaSource: URL]
    @State private var needsAccessibility = false

    private var players: [MediaSource] {
        settings.mediaSourcePriority.filter { applications[$0] != nil }
    }

    var body: some View {
        Form {
            Section(L10n.text(.general)) {
                Picker(L10n.text(.language), selection: $settings.language) {
                    ForEach(AppLanguage.allCases) { language in
                        Text(language.displayName).tag(language)
                    }
                }

                Toggle(
                    L10n.text(.launchAtLogin),
                    isOn: Binding(
                        get: { launchAtLoginManager.isEnabled },
                        set: { launchAtLoginManager.setEnabled($0) }
                    )
                )

                if let errorMessage = launchAtLoginManager.errorMessage {
                    Text(errorMessage)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }

            if players.count > 1 {
                Section {
                    List {
                        ForEach(
                            Array(players.enumerated()),
                            id: \.element.id
                        ) { index, source in
                            MediaSourcePriorityRow(
                                source: source,
                                applicationURL: applications[source],
                                priority: index + 1
                            )
                            .listRowInsets(
                                EdgeInsets(top: 2, leading: 8, bottom: 2, trailing: 8)
                            )
                            .listRowBackground(Color.clear)
                        }
                        .onMove { sourceOffsets, destinationOffset in
                            settings.mediaSourcePriority.move(
                                fromOffsets: sourceOffsets,
                                toOffset: destinationOffset
                            )
                        }
                    }
                    .environment(\.defaultMinListRowHeight, 30)
                    .listStyle(.plain)
                    .scrollDisabled(true)
                    .scrollContentBackground(.hidden)
                    .background(.clear)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .frame(height: CGFloat(players.count) * 34)
                } header: {
                    Text(L10n.text(.mediaPriority))
                }
                .help(L10n.text(.mediaPriorityHint))
            }

            if players.contains(where: { issues[$0] != nil }) {
                Section {
                    ForEach(players) { source in
                        if let issue = issues[source] {
                            LabeledContent(source.displayName, value: issue.message)
                                .foregroundStyle(.secondary)
                        }
                    }
                    if players.contains(where: { issues[$0] == .permission }) {
                        Link(L10n.text(.openAutomation), destination: URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!)
                    }
                }
            }

            if applications[.appleMusic] != nil {
                qualitySection
            }
        }
        .formStyle(.grouped)
        .onAppear {
            launchAtLoginManager.refresh()
            updatePermission()
        }
        .onChange(of: settings.audioQualityRecognitionEnabled) { _, _ in updatePermission() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            updatePermission()
        }
    }

    private func updatePermission() {
        needsAccessibility = settings.audioQualityRecognitionEnabled && !AXIsProcessTrusted()
    }

    private var qualitySection: some View {
        Section {
            Toggle(L10n.text(.showAppleMusicQuality), isOn: Binding(
                get: { settings.audioQualityRecognitionEnabled },
                set: { audioQualityManager.setRecognitionEnabled($0, promptForPermission: $0) }
            ))
            if settings.audioQualityRecognitionEnabled {
                if needsAccessibility {
                    Button(L10n.text(.openAccessibilitySettings)) { AccessibilitySettingsOpener.open() }
                }
                if settings.hideUnsupportedQualityDetails {
                    Button(L10n.text(.restoreSpotifyHint)) { settings.hideUnsupportedQualityDetails = false }
                }
            }
        } header: {
            Text(L10n.text(.qualityRecognition))
        } footer: {
            if settings.audioQualityRecognitionEnabled {
                Text(L10n.text(.qualityRecognitionHint))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

private struct MediaSourcePriorityRow: View {
    let source: MediaSource
    let applicationURL: URL?
    let priority: Int

    var body: some View {
        HStack(spacing: 8) {
            MediaSourceIcon(source: source, applicationURL: applicationURL)
                .frame(width: 20, height: 20)

            Text(source.displayName)
                .font(.callout)

            Spacer()

            Text("\(priority)")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 12, alignment: .trailing)

            Image(systemName: "line.3.horizontal")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
        .frame(minHeight: 28)
        .contentShape(Rectangle())
    }
}

private struct MediaSourceIcon: View {
    let source: MediaSource
    let applicationURL: URL?

    var body: some View {
        Group {
            if let icon = applicationIcon {
                Image(nsImage: icon)
                    .resizable()
                    .scaledToFit()
            } else {
                Image(systemName: source.fallbackSymbolName)
                    .resizable()
                    .scaledToFit()
                    .padding(4)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityHidden(true)
    }

    private var applicationIcon: NSImage? {
        guard let applicationURL else { return nil }
        return NSWorkspace.shared.icon(forFile: applicationURL.path)
    }
}
