import AppKit
import Combine
import SwiftUI

@MainActor
final class StatusBarController: NSObject, ObservableObject {
    private let manager: NowPlayingManager
    private let settings: AppSettings
    private let audioQualityManager: AudioQualityManager
    private let launchAtLoginManager: LaunchAtLoginManager
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let statusItemContentView = StatusItemContentView()
    private let detailsPanel: DetailsPanelController
    private var preferencesWindowController: PreferencesWindowController?
    private let spectrum: SpectrumSession
    private var diagnostics: ImmersiveDiagnostics?
    private var panels: [String: NotchPanel] = [:]
    private var presenting: Bool { panels.values.contains { $0.isPresenting } }
    private var favoriteObserver: AnyCancellable?
    private var modeObserver: AnyCancellable?
    private var lastPresentation: StatusBarPresentation?
    private var presentationObserver: StatusBarPresentationObserver?

    init(
        manager: NowPlayingManager,
        settings: AppSettings,
        audioQualityManager: AudioQualityManager,
        launchAtLoginManager: LaunchAtLoginManager,
        spectrumSession: SpectrumSession? = nil
    ) {
        self.spectrum = spectrumSession ?? SpectrumSession()
        self.manager = manager
        self.settings = settings
        self.audioQualityManager = audioQualityManager
        self.launchAtLoginManager = launchAtLoginManager
        detailsPanel = DetailsPanelController(
            manager: manager,
            settings: settings,
            audioQualityManager: audioQualityManager
        )
        super.init()

        diagnostics = ImmersiveDiagnostics(manager: manager, spectrum: spectrum)
        configureStatusButton()
        statusItemContentView.onMenuAppearanceChange = { [weak self] in
            guard let self else { return }
            for panel in self.panels.values where panel.layout.transparent {
                panel.appearance = self.menuAppearance
            }
        }
        favoriteObserver = manager.$favoriteFeedback.sink { [weak self] symbol in
            self?.statusItemContentView.showFavoriteFeedback(symbol)
        }
        observePresentationChanges()
        modeObserver = settings.$presentationMode
            .combineLatest(settings.$disabledDisplays, NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
                .map { _ in () }.prepend(()))
            // @Published emits before storage changes. Constructing a new panel inside
            // that callback would give its spectrum subscriber the previous track.
            .combineLatest(manager.$mediaInfo.map { media in
                media?.playbackState == .playing || media?.playbackState == .paused
            }.removeDuplicates().receive(on: DispatchQueue.main))
            .sink { [weak self] selection, active in
                self?.switchPresentation(to: active ? selection.0 : .classic, disabled: selection.1)
            }
    }

    deinit {
        NSStatusBar.system.removeStatusItem(statusItem)
    }

    // The system menu may use VibrantLight even when the app uses Dark Aqua.
    // Map its foreground mode to a plain appearance for the clear NSPanel.
    private var menuAppearance: NSAppearance? {
        let appearance = statusItemContentView.effectiveAppearance
        return appearance.bestMatch(from: [.aqua, .darkAqua]).flatMap { NSAppearance(named: $0) }
    }

    private func switchPresentation(to mode: PresentationMode, disabled: Set<String>) {
        let targets = mode == .immersive
            ? ImmersiveDisplay.enabled(ImmersiveDisplay.connected, excluding: disabled) : []
        for (id, panel) in panels where !targets.contains(where: { $0.id == id && $0.layout == panel.layout }) {
            if targets.isEmpty {
                panel.retract { [weak self, weak panel] in
                    guard let self, self.panels[id] === panel else { return }
                    self.panels[id] = nil
                }
            } else {
                panel.detach()
                panels[id] = nil
            }
        }
        for target in targets {
            if let panel = panels[target.id] {
                panel.present()
                continue
            }
            let panel = NotchPanel(layout: target.layout, manager: manager, settings: settings,
                                   quality: audioQualityManager, spectrum: spectrum)
            if target.layout.transparent { panel.appearance = menuAppearance }
            panel.onMenu = { [weak self] event, view in
                guard let self else { return }
                NSMenu.popUpContextMenu(self.makeContextMenu(), with: event, for: view)
            }
            panels[target.id] = panel
            panel.present()
        }
        if let lastPresentation { updateStatusButton(with: lastPresentation) }
    }

    private func configureStatusButton() {
        guard let button = statusItem.button else { return }

        button.target = self
        button.action = #selector(handleStatusButtonClick(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        button.image = nil
        button.title = ""
        statusItemContentView.frame = button.bounds
        statusItemContentView.autoresizingMask = [.width, .height]
        button.addSubview(statusItemContentView)
    }

    private func observePresentationChanges() {
        presentationObserver = StatusBarPresentationObserver(
            manager: manager,
            settings: settings,
            audioQualityManager: audioQualityManager
        ) { [weak self] presentation in
            guard let self else { return }
            // Media can arrive one run-loop turn before the notch is presented.
            // Let switchPresentation apply this snapshot without briefly opening
            // a classic capture and artwork request first.
            if presentation.isPlaying, !self.presenting,
               self.settings.presentationMode == .immersive, !ImmersiveDisplay.connected.isEmpty {
                self.lastPresentation = presentation
                return
            }
            self.updateStatusButton(with: presentation)
        }
    }

    private func updateStatusButton(with presentation: StatusBarPresentation) {
        lastPresentation = presentation
        let hidden = presenting || presentation.isHidden
        // The notch manages capture itself while presenting, including full-screen suppression.
        if !presenting {
            spectrum.select(hidden ? nil : presentation.spectrumSource)
        }
        statusItem.isVisible = !hidden
        if hidden {
            statusItemContentView.clear()
            detailsPanel.close()
            return
        }

        guard let button = statusItem.button else { return }
        button.toolTip = presentation.accessibilityLabel
        statusItem.length = presentation.statusItemLength
        statusItemContentView.frame = button.bounds
        statusItemContentView.update(with: presentation, spectrum: spectrum)
    }

    @objc private func handleStatusButtonClick(_ sender: NSStatusBarButton) {
        switch NSApp.currentEvent?.type {
        case .rightMouseUp:
            detailsPanel.close()
            makeContextMenu().popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height), in: sender)
        case .leftMouseUp where NSApp.currentEvent?.modifierFlags.contains(.option) == true && manager.mediaInfo?.isFavorite != nil:
            manager.toggleFavorite()
        default:
            toggleDetailsPopover(from: sender)
        }
    }

    private func toggleDetailsPopover(from button: NSStatusBarButton) {
        detailsPanel.toggle(relativeTo: button)
    }

    @objc private func selectMode(_ sender: NSMenuItem) {
        guard let mode = sender.representedObject as? PresentationMode,
              mode == .classic || !ImmersiveDisplay.connected.isEmpty else { return }
        settings.presentationMode = mode
    }

    func makeContextMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let supportsImmersive = !ImmersiveDisplay.connected.isEmpty
        let selected = supportsImmersive ? settings.presentationMode : .classic
        for mode in [PresentationMode.classic, .immersive] {
            let item = NSMenuItem(title: L10n.text(mode == .classic ? .classic : .immersive),
                                  action: #selector(selectMode(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = mode
            item.isEnabled = mode == .classic || supportsImmersive
            item.state = selected == mode ? .on : .off
            menu.addItem(item)
        }
        menu.addItem(.separator())

        let preferencesItem = NSMenuItem(
            title: L10n.text(.settings),
            action: #selector(showPreferences),
            keyEquivalent: ","
        )
        preferencesItem.target = self
        preferencesItem.image = NSImage(
            systemSymbolName: "gearshape",
            accessibilityDescription: L10n.text(.settings)
        )
        menu.addItem(preferencesItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: L10n.text(.quit),
            action: #selector(quitApplication),
            keyEquivalent: "q"
        )
        quitItem.target = self
        quitItem.image = NSImage(
            systemSymbolName: "power",
            accessibilityDescription: L10n.text(.quit)
        )
        menu.addItem(quitItem)

        return menu
    }

    @objc private func showPreferences() {
        if preferencesWindowController == nil {
            preferencesWindowController = PreferencesWindowController(
                settings: settings,
                manager: manager,
                audioQualityManager: audioQualityManager,
                launchAtLoginManager: launchAtLoginManager,
                spectrum: spectrum
            )
        }

        preferencesWindowController?.showWindow(nil)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    @objc private func quitApplication() {
        manager.stopMonitoring()
        panels.values.forEach { $0.detach() }
        Task { [audioQualityManager, spectrum] in
            await spectrum.stop()
            await audioQualityManager.stopMonitoring()
            NSApplication.shared.terminate(nil)
        }
    }
}

@MainActor
private final class PreferencesWindowController: NSWindowController {
    private var languageCancellable: AnyCancellable?
    init(
        settings: AppSettings,
        manager: NowPlayingManager,
        audioQualityManager: AudioQualityManager,
        launchAtLoginManager: LaunchAtLoginManager,
        spectrum: SpectrumSession
    ) {
        let rootView = PreferencesView(
            settings: settings,
            manager: manager,
            audioQualityManager: audioQualityManager,
            launchAtLoginManager: launchAtLoginManager
        )
        let hostingController = NSHostingController(rootView: rootView.environmentObject(spectrum))
        let window = NSWindow(contentViewController: hostingController)

        window.title = L10n.text(.preferences, language: settings.language)
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.toolbarStyle = .expanded
        window.isReleasedWhenClosed = false
        window.setContentSize(PreferencesView.contentSize)
        window.center()

        super.init(window: window)

        languageCancellable = settings.$language.sink { [weak window] language in
            window?.title = L10n.text(.preferences, language: language)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}
