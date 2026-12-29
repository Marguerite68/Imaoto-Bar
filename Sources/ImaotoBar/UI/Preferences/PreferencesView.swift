import AppKit
import SwiftUI

struct PreferencesView: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var manager: NowPlayingManager
    @ObservedObject var audioQualityManager: AudioQualityManager
    @ObservedObject var launchAtLoginManager: LaunchAtLoginManager
    @State private var selectedTab: PreferencesTab = .display

    var body: some View {
        Group {
            switch selectedTab {
            case .display:
            DisplayPreferencesView(
                settings: settings,
                manager: manager,
                audioQualityManager: audioQualityManager
            )
                .padding(.horizontal, 20)
                .padding(.bottom, 20)

            case .general:
                GeneralPreferencesView(
                    issues: manager.issues,
                    settings: settings,
                    launchAtLoginManager: launchAtLoginManager
                )
                    .padding(20)

            case .about:
                AboutPreferencesView()
                .padding(.horizontal, 20)
                .padding(.bottom, 20)
            }
        }
        .frame(width: 540, height: 500)
        .environment(\.locale, settings.language.locale)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker(
                    L10n.text(.preferences, language: settings.language),
                    selection: $selectedTab
                ) {
                    ForEach(PreferencesTab.allCases) { tab in
                        Text(tab.title(language: settings.language)).tag(tab)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 210)
                // AppKit retains toolbar items between SwiftUI body updates.
                // A language-specific identity replaces the cached segmented control.
                .id(settings.language)
            }
        }
    }
}

private enum PreferencesTab: CaseIterable, Identifiable {
    case display
    case general
    case about

    var id: Self { self }

    func title(language: AppLanguage) -> String {
        switch self {
        case .display: L10n.text(.display, language: language)
        case .general: L10n.text(.general, language: language)
        case .about: L10n.text(.about, language: language)
        }
    }
}

private struct DisplayPreferencesView: View {
    @State private var displays = ImmersiveDisplay.connected
    @State private var previewID = ""

    private var enabledDisplays: [ImmersiveDisplay] {
        ImmersiveDisplay.enabled(displays, excluding: settings.disabledDisplays)
    }

    private var previewDisplay: ImmersiveDisplay? {
        enabledDisplays.first { $0.id == previewID } ?? enabledDisplays.first
    }

    @ViewBuilder private var displayControls: some View {
        if displays.count > 1 {
            Section(L10n.text(.displays)) {
                ForEach(displays) { display in
                    let active = enabledDisplays.contains(display)
                    Toggle(isOn: Binding(get: { active }, set: { value in
                        settings.disabledDisplays = ImmersiveDisplay.updating(
                            displays, disabled: settings.disabledDisplays, id: display.id, enabled: value)
                    })) {
                        VStack(alignment: .leading) {
                            Text(display.name)
                            Text(L10n.text(display.layout.transparent ? .transparentStyle : .notchStyle))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .disabled(active && enabledDisplays.count == 1)
                }
            }
        }
        if displays.contains(where: { $0.layout.transparent }) {
            Section(L10n.text(.transparentStyle)) {
                Toggle(L10n.text(.announceTrack), isOn: $settings.announceTrack)
            }
        }
    }
    @EnvironmentObject private var spectrum: SpectrumSession
    @ObservedObject var settings: AppSettings
    @ObservedObject var manager: NowPlayingManager
    private var mediaInfo: MediaInfo? { manager.mediaInfo }
    @ObservedObject var audioQualityManager: AudioQualityManager
    @State private var maximumCharactersInput: String
    @FocusState private var isMaximumCharactersFieldFocused: Bool

    init(
        settings: AppSettings,
        manager: NowPlayingManager,
        audioQualityManager: AudioQualityManager
    ) {
        _settings = ObservedObject(wrappedValue: settings)
        _manager = ObservedObject(wrappedValue: manager)
        _audioQualityManager = ObservedObject(wrappedValue: audioQualityManager)
        _maximumCharactersInput = State(initialValue: String(settings.maximumCharacters))
    }

    private var previewPresentation: StatusBarPresentation {
        let previewMedia = mediaInfo ?? Self.previewMedia.replacingPlaybackState(with: .playing)
        return StatusBarPresentation(
            mediaInfo: previewMedia,
            displayMode: settings.displayMode,
            hideStatusItemWhenNoMedia: settings.hideStatusItemWhenNoMedia,
            maximumCharacters: settings.maximumCharacters,
            scrollingEnabled: settings.scrollingEnabled,
            marqueeMode: settings.marqueeMode,
            scrollingSpeed: settings.scrollingSpeed,
            fontWeight: settings.fontWeight,
            audioQuality: audioQualityManager.quality
        )
    }

    var body: some View {
        Form {
            Section(L10n.text(settings.presentationMode == .immersive ? .immersiveMode : .classicMode)) {
                Text(L10n.text(settings.presentationMode == .immersive ? .spectrumHint : .classicHint))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(alignment: .center, spacing: 12) {
                    Text(L10n.text(settings.presentationMode == .immersive ? .configureClassicHint : .configureImmersiveHint,
                                   language: settings.language))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button(L10n.text(settings.presentationMode == .immersive ? .switchToClassic : .switchToImmersive)) {
                        settings.presentationMode = settings.presentationMode == .immersive ? .classic : .immersive
                    }
                    .buttonStyle(.bordered)
                    .fixedSize()
                    .disabled(settings.presentationMode == .classic && displays.isEmpty)
                }

                if let issue = spectrum.issue {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(L10n.text(issue == .silent ? .spectrumSilent : .spectrumUnavailable))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        HStack {
                            Button(L10n.text(.retrySpectrum)) { spectrum.retry() }
                            Button(L10n.text(.openSystemSettings)) {
                                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
                                    NSWorkspace.shared.open(url)
                                }
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
            }

            if settings.presentationMode == .immersive { displayControls }

            Section(L10n.text(.preview)) {
                if settings.presentationMode == .immersive {
                    if enabledDisplays.count > 1 {
                        Picker(L10n.text(.display), selection: Binding(
                            get: { previewDisplay?.id ?? "" }, set: { previewID = $0 }
                        )) {
                            ForEach(enabledDisplays) { display in Text(display.name).tag(display.id) }
                        }
                    }
                    ImmersivePreview(
                        manager: manager, sampleMedia: Self.previewMedia.replacingPlaybackState(with: .paused),
                        settings: settings, quality: audioQualityManager, meter: spectrum.meter,
                        displayLayout: previewDisplay?.layout
                    ).id(previewDisplay?.id)
                    if mediaInfo == nil {
                        Text(L10n.text(.previewSample, language: settings.language))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    HStack(spacing: 6) {
                        ClassicPlaybackIconPreview(presentation: previewPresentation, spectrum: spectrum)
                            .frame(width: ClassicPlaybackIcon.spectrumWidth, height: MenuBarLayout.iconWidth)
                            .accessibilityHidden(true)
                        if !previewPresentation.title.isEmpty {
                            MarqueeTextPreview(presentation: previewPresentation)
                                .frame(
                                    width: previewPresentation.textViewportWidth,
                                    height: 18
                                )
                        }
                        if let quality = audioQualityManager.quality {
                            QualityBadgeView(tier: quality.tier)
                        }
                    }
                    .font(.system(size: 13))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                }

                if mediaInfo == nil {
                    Label(
                        L10n.text(.noMediaWarning),
                        systemImage: "exclamationmark.triangle"
                    )
                    .font(.caption)
                    .foregroundStyle(.orange)
                }
            }

            if settings.presentationMode == .classic {
                Section(L10n.text(.menuBarDisplay)) {
                    Picker(L10n.text(.displayContent), selection: $settings.displayMode) {
                        ForEach(MenuBarDisplayMode.allCases) { mode in
                            VStack(alignment: .leading) {
                                Text(mode.displayName)
                                HStack(spacing: 4) {
                                    Image(systemName: "waveform")
                                    if let text = mode.exampleText { Text(verbatim: text) }
                                }
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .accessibilityHidden(true)
                            }
                            .tag(mode)
                        }
                    }
                    .pickerStyle(.radioGroup)

                    Toggle(
                        L10n.text(.hideWhenNoMedia),
                        isOn: $settings.hideStatusItemWhenNoMedia
                    )

                    Picker(L10n.text(.fontWeight), selection: $settings.fontWeight) {
                        ForEach(MenuBarFontWeight.allCases) { weight in
                            Text(weight.displayName).tag(weight)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                Section(L10n.text(.scrollingDisplay)) {
                    HStack(spacing: 8) {
                        Text(L10n.text(.maximumCharacters))
                            .font(.body)
                        Spacer(minLength: 16)

                        Button {
                            adjustMaximumCharacters(by: -MarqueeSettingRange.characterStep)
                        } label: {
                            Image(systemName: "minus")
                        }
                        .disabled(settings.maximumCharacters <= MarqueeSettingRange.minimumCharacters)

                        TextField("", text: $maximumCharactersInput)
                            .labelsHidden()
                            .frame(width: 42)
                            .multilineTextAlignment(.center)
                            .focused($isMaximumCharactersFieldFocused)
                            .onSubmit(commitMaximumCharactersInput)
                            .onChange(of: maximumCharactersInput) { _, newValue in
                                applyValidMaximumCharacters(newValue)
                            }

                        Button {
                            adjustMaximumCharacters(by: MarqueeSettingRange.characterStep)
                        } label: {
                            Image(systemName: "plus")
                        }
                        .disabled(settings.maximumCharacters >= MarqueeSettingRange.maximumCharacters)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Text(
                        String(
                            format: L10n.text(.characterRange),
                            locale: settings.language.locale,
                            MarqueeSettingRange.minimumCharacters,
                            MarqueeSettingRange.maximumCharacters
                        )
                    )
                    .font(.caption)
                    .foregroundColor(isMaximumCharactersInputValid ? .secondary : .red)

                    Toggle(L10n.text(.autoScroll), isOn: $settings.scrollingEnabled)

                    if settings.scrollingEnabled {
                        Picker(L10n.text(.scrollingMode), selection: $settings.marqueeMode) {
                            ForEach(MarqueeMode.allCases) { mode in
                                Text(mode.displayName).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)

                        speedControl($settings.scrollingSpeed)
                    }
                }
            } else {
                Section(L10n.text(.scrollingDisplay)) {
                    speedControl($settings.immersiveScrollingSpeed)
                }
            }

            Section(L10n.text(.qualityRecognition)) {
                Toggle(
                    L10n.text(.showAppleMusicQuality),
                    isOn: Binding(
                        get: { settings.audioQualityRecognitionEnabled },
                        set: { enabled in
                            audioQualityManager.setRecognitionEnabled(
                                enabled,
                                promptForPermission: enabled
                            )
                        }
                    )
                )

                if settings.audioQualityRecognitionEnabled {
                    Text(L10n.text(.qualityRecognitionHint))
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    if audioQualityManager.unavailableReason == .accessibilityPermissionRequired {
                        Button(L10n.text(.openAccessibilitySettings)) {
                            AccessibilitySettingsOpener.open()
                        }
                        .controlSize(.small)
                    }
                }
            }

        }
        .formStyle(.grouped)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            displays = ImmersiveDisplay.connected
        }
        .onAppear {
            clearMaximumCharactersFocus()
        }
        .onDisappear {
            isMaximumCharactersFieldFocused = false
        }
        .onChange(of: isMaximumCharactersFieldFocused) { _, isFocused in
            if !isFocused {
                commitMaximumCharactersInput()
            }
        }
        .onChange(of: settings.presentationMode) { _, mode in
            if mode == .immersive {
                maximumCharactersInput = String(settings.maximumCharacters)
                clearMaximumCharactersFocus()
            }
        }
        .onChange(of: settings.maximumCharacters) { _, newValue in
            if !isMaximumCharactersFieldFocused {
                maximumCharactersInput = String(newValue)
            }
        }
    }

    private func speedControl(_ speed: Binding<Double>) -> some View {
        LabeledContent(L10n.text(.scrollingSpeed)) {
            HStack(spacing: 6) {
                Image(systemName: "tortoise.fill")
                    .foregroundStyle(.secondary)
                Slider(
                    value: speed,
                    in: MarqueeSettingRange.minimumSpeed...MarqueeSettingRange.maximumSpeed,
                    step: MarqueeSettingRange.speedStep
                )
                Image(systemName: "hare.fill")
                    .foregroundStyle(.secondary)
                Text("\(Int(speed.wrappedValue)) pt/s")
                    .monospacedDigit()
                    .frame(width: 58, alignment: .trailing)
            }
        }
    }

    private var isMaximumCharactersInputValid: Bool {
        guard let value = Int(maximumCharactersInput) else { return false }
        return (MarqueeSettingRange.minimumCharacters...MarqueeSettingRange.maximumCharacters)
            .contains(value)
    }

    private func clearMaximumCharactersFocus() {
        isMaximumCharactersFieldFocused = false
        DispatchQueue.main.async {
            isMaximumCharactersFieldFocused = false
        }
    }

    private func applyValidMaximumCharacters(_ input: String) {
        guard settings.presentationMode == .classic, let value = Int(input),
              (MarqueeSettingRange.minimumCharacters...MarqueeSettingRange.maximumCharacters)
                .contains(value) else { return }
        settings.maximumCharacters = value
    }

    private func commitMaximumCharactersInput() {
        guard settings.presentationMode == .classic else {
            maximumCharactersInput = String(settings.maximumCharacters)
            return
        }
        let enteredValue = Int(maximumCharactersInput) ?? settings.maximumCharacters
        let clampedValue = min(
            max(enteredValue, MarqueeSettingRange.minimumCharacters),
            MarqueeSettingRange.maximumCharacters
        )
        settings.maximumCharacters = clampedValue
        maximumCharactersInput = String(clampedValue)
    }

    private func adjustMaximumCharacters(by delta: Int) {
        let newValue = min(
            max(
                settings.maximumCharacters + delta,
                MarqueeSettingRange.minimumCharacters
            ),
            MarqueeSettingRange.maximumCharacters
        )
        settings.maximumCharacters = newValue
        maximumCharactersInput = String(newValue)
    }

    private static let previewMedia = MediaInfo(
        id: "settings-preview",
        title: "Blinding Lights (Live From ImaotoBar)",
        artist: "The Weeknd",
        album: "After Hours",
        application: .appleMusic,
        playbackState: .playing
    )
}

private struct GeneralPreferencesView: View {
    let issues: [MediaSource: MediaIssue]
    @ObservedObject var settings: AppSettings
    @ObservedObject var launchAtLoginManager: LaunchAtLoginManager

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

            Section(L10n.text(.mediaPriority)) {
                List {
                    ForEach(
                        Array(settings.mediaSourcePriority.enumerated()),
                        id: \.element.id
                    ) { index, source in
                        MediaSourcePriorityRow(
                            source: source,
                            issue: issues[source],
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
                .scrollContentBackground(.hidden)
                .background(.clear)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .frame(height: CGFloat(settings.mediaSourcePriority.count) * 32)

                if issues.values.contains(.permission) {
                    Link(L10n.text(.openAutomation), destination: URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!)
                }
                Text(L10n.text(.mediaPriorityHint))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear {
            launchAtLoginManager.refresh()
        }
    }

}

private struct MediaSourcePriorityRow: View {
    let source: MediaSource
    let issue: MediaIssue?
    let priority: Int

    var body: some View {
        HStack(spacing: 8) {
            MediaSourceIcon(source: source, applicationURL: applicationURL)
                .frame(width: 20, height: 20)

            Text(source.displayName)
                .font(.callout)

            Spacer()

            if let issue {
                Text(issue.message)
                    .font(.caption2)
                    .foregroundStyle(.orange)
            } else if applicationURL == nil {
                Text(L10n.text(.notInstalled))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(.quaternary, in: Capsule())
            }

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

    private var applicationURL: URL? {
        guard let url = NSWorkspace.shared.urlForApplication(
            withBundleIdentifier: source.bundleIdentifier
        ), FileManager.default.fileExists(atPath: url.path) else { return nil }
        return url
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

private struct AboutPreferencesView: View {
    private let repositoryURL = URL(
        string: "https://github.com/Marguerite68/Imaoto-Bar"
    )!
    private let version = Bundle.main.object(
        forInfoDictionaryKey: "CFBundleShortVersionString"
    ) as? String ?? "—"

    var body: some View {
        VStack(spacing: 12) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .scaledToFit()
                .frame(width: 64, height: 64)
            Text("ImaotoBar")
                .font(.title2.weight(.semibold))
            Text("Version \(version)")
                .foregroundStyle(.secondary)
            Text(L10n.text(.appDescription))
                .font(.callout)
                .foregroundStyle(.secondary)

            Link(destination: repositoryURL) {
                GitHubIcon()
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.borderless)
            .help(L10n.text(.openRepository))
            .accessibilityLabel(L10n.text(.openRepository))

            (Text("Made with ") + Text("❤️") + Text(" by Marguerite"))
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct GitHubIcon: View {
    private static let image = Bundle.main
        .url(forResource: "github", withExtension: "svg", subdirectory: "Assets")
        .flatMap(NSImage.init(contentsOf:))

    var body: some View {
        Group {
            if let image = Self.image {
                Image(nsImage: image)
                    .resizable()
                    .renderingMode(.template)
                    .scaledToFit()
            } else {
                Image(systemName: "link")
            }
        }
        .foregroundStyle(.primary)
    }
}
