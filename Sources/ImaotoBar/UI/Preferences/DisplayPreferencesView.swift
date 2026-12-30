import SwiftUI

struct DisplayPreferencesView: View {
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
                        HStack {
                            Text(display.name)
                            Spacer()
                            Text(L10n.text(display.layout.transparent ? .transparentStyle : .notchStyle))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .disabled(active && enabledDisplays.count == 1)
                }
            }
        }
    }

    let hasPlayers: Bool
    private var showsText: Bool {
        settings.presentationMode == .classic && settings.displayMode != .iconOnly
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
        audioQualityManager: AudioQualityManager,
        hasPlayers: Bool
    ) {
        self.hasPlayers = hasPlayers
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
            Section {
                Picker(L10n.text(.displayMode), selection: $settings.presentationMode) {
                    Text(L10n.text(.classic)).tag(PresentationMode.classic)
                    Text(L10n.text(.immersive)).tag(PresentationMode.immersive)
                        .disabled(displays.isEmpty)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 210)
                .frame(maxWidth: .infinity)

                preview
                if let issue = spectrum.issue, mediaInfo?.playbackState == .playing {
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
            } header: {
                HStack {
                    Text(L10n.text(.displayMode))
                    if mediaInfo == nil && hasPlayers {
                        Spacer()
                        Text(L10n.text(.previewSample))
                            .foregroundStyle(.secondary)
                    }
                }
            }

            if settings.presentationMode == .classic {
                Section(L10n.text(.menuBarDisplay)) {
                    Picker(L10n.text(.displayContent), selection: $settings.displayMode) {
                        ForEach(MenuBarDisplayMode.allCases) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }
                    .pickerStyle(.menu)

                    if showsText {
                        Picker(L10n.text(.fontWeight), selection: $settings.fontWeight) {
                            ForEach(MenuBarFontWeight.allCases) { weight in
                                Text(weight.displayName).tag(weight)
                            }
                        }
                        .pickerStyle(.segmented)
                    }
                    Toggle(L10n.text(.hideWhenNoMedia), isOn: $settings.hideStatusItemWhenNoMedia)
                }

                if showsText {
                    Section(L10n.text(.scrollingDisplay)) {
                        characterLimit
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
                }
            } else {
                displayControls
                Section(L10n.text(.displayBehavior)) {
                    if enabledDisplays.contains(where: { $0.layout.transparent }) {
                        Toggle(L10n.text(.announceTrack), isOn: $settings.announceTrack)
                    }
                    speedControl($settings.immersiveScrollingSpeed)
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
        .onChange(of: showsText) { _, visible in
            if !visible {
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

    private var preview: some View {
        VStack(spacing: 8) {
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
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            }

            if mediaInfo == nil && !hasPlayers {
                Text(L10n.text(.installPlayer))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var characterLimit: some View {
        VStack(alignment: .leading, spacing: 4) {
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

                TextField(L10n.text(.maximumCharacters), text: $maximumCharactersInput)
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

            if !isMaximumCharactersInputValid {
                Text(String(format: L10n.text(.characterRange), locale: settings.language.locale,
                            MarqueeSettingRange.minimumCharacters, MarqueeSettingRange.maximumCharacters))
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
    }

    private func speedControl(_ speed: Binding<Double>) -> some View {
        LabeledContent(L10n.text(.scrollingSpeed)) {
            HStack(spacing: 6) {
                Image(systemName: "tortoise.fill")
                    .foregroundStyle(.secondary)
                Slider(
                    value: Binding(get: { speed.wrappedValue }, set: {
                        speed.wrappedValue = MarqueeSettingRange.snappedSpeed($0)
                    }),
                    in: MarqueeSettingRange.minimumSpeed...MarqueeSettingRange.maximumSpeed
                )
                .frame(width: 158)
                .accessibilityLabel(L10n.text(.scrollingSpeed))
                .accessibilityValue("\(Int(speed.wrappedValue)) pt/s")
                .accessibilityAdjustableAction { direction in
                    let delta = direction == .increment ? 1.0 : -1.0
                    speed.wrappedValue = MarqueeSettingRange.snappedSpeed(
                        speed.wrappedValue + delta * MarqueeSettingRange.speedStep)
                }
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
