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
    private var diagnostics: NotchDiagnostics?
    private var notch: NotchPanel?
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

        diagnostics = NotchDiagnostics(manager: manager, spectrum: spectrum)
        configureStatusButton()
        favoriteObserver = manager.$favoriteFeedback.sink { [weak self] symbol in
            self?.statusItemContentView.showFavoriteFeedback(symbol)
        }
        observePresentationChanges()
        modeObserver = settings.$presentationMode
            .combineLatest(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
                .map { _ in () }.prepend(()))
            // @Published emits before storage changes. Constructing a new panel inside
            // that callback would give its spectrum subscriber the previous track.
            .combineLatest(manager.$mediaInfo.map { media in
                media?.playbackState == .playing || media?.playbackState == .paused
            }.removeDuplicates().receive(on: DispatchQueue.main))
            .sink { [weak self] selection, active in
                self?.switchPresentation(to: active ? selection.0 : .classic)
            }
    }

    deinit {
        NSStatusBar.system.removeStatusItem(statusItem)
    }

    private func switchPresentation(to mode: PresentationMode) {
        let layout = mode == .immersive ? NotchLayout.current : nil
        if let layout {
            if let notch, notch.layout == layout {
                notch.present()
            } else {
                notch?.detach()
                let panel = NotchPanel(layout: layout, manager: manager, settings: settings,
                                       quality: audioQualityManager, spectrum: spectrum)
                panel.onMenu = { [weak self] event, view in
                    guard let self else { return }
                    NSMenu.popUpContextMenu(self.makeContextMenu(), with: event, for: view)
                }
                notch = panel
                panel.present()
            }
        } else if let notch {
            notch.retract { [weak self, weak notch] in
                guard let self, self.notch === notch else { return }
                self.notch = nil
            }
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
            if presentation.isPlaying, self.notch?.isPresenting != true,
               self.settings.presentationMode == .immersive, NotchLayout.current != nil {
                self.lastPresentation = presentation
                return
            }
            self.updateStatusButton(with: presentation)
        }
    }

    private func updateStatusButton(with presentation: StatusBarPresentation) {
        lastPresentation = presentation
        let hidden = notch?.isPresenting == true || presentation.isHidden
        // The notch manages capture itself while presenting, including full-screen suppression.
        if notch?.isPresenting != true {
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
              mode == .classic || NotchLayout.current != nil else { return }
        settings.presentationMode = mode
    }

    func makeContextMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let supportsNotch = NotchLayout.current != nil
        let selected = supportsNotch ? settings.presentationMode : .classic
        for mode in [PresentationMode.classic, .immersive] {
            let item = NSMenuItem(title: L10n.text(mode == .classic ? .classic : .immersive),
                                  action: #selector(selectMode(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = mode
            item.isEnabled = mode == .classic || supportsNotch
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
        notch?.detach()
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
        window.setContentSize(NSSize(width: 540, height: 500))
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
