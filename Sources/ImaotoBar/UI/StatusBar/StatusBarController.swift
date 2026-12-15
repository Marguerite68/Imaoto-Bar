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
    private var presentationObserver: StatusBarPresentationObserver?

    init(
        manager: NowPlayingManager,
        settings: AppSettings,
        audioQualityManager: AudioQualityManager,
        launchAtLoginManager: LaunchAtLoginManager
    ) {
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

        configureStatusButton()
        observePresentationChanges()
    }

    deinit {
        NSStatusBar.system.removeStatusItem(statusItem)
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
            self?.updateStatusButton(with: presentation)
        }
    }

    private func updateStatusButton(with presentation: StatusBarPresentation) {
        guard let button = statusItem.button else { return }

        statusItem.isVisible = !presentation.isHidden
        if presentation.isHidden {
            statusItemContentView.clear()
            detailsPanel.close()
            return
        }

        button.toolTip = presentation.accessibilityLabel
        statusItem.length = presentation.statusItemLength
        statusItemContentView.frame = button.bounds
        statusItemContentView.update(with: presentation)
    }

    @objc private func handleStatusButtonClick(_ sender: NSStatusBarButton) {
        switch NSApp.currentEvent?.type {
        case .rightMouseUp:
            detailsPanel.close()
            showContextMenu(from: sender)
        default:
            toggleDetailsPopover(from: sender)
        }
    }

    private func toggleDetailsPopover(from button: NSStatusBarButton) {
        detailsPanel.toggle(relativeTo: button)
    }

    private func showContextMenu(from button: NSStatusBarButton) {
        let menu = NSMenu()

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

        menu.popUp(
            positioning: nil,
            at: NSPoint(x: 0, y: button.bounds.height),
            in: button
        )
    }

    @objc private func showPreferences() {
        if preferencesWindowController == nil {
            preferencesWindowController = PreferencesWindowController(
                settings: settings,
                manager: manager,
                audioQualityManager: audioQualityManager,
                launchAtLoginManager: launchAtLoginManager
            )
        }

        preferencesWindowController?.showWindow(nil)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    @objc private func quitApplication() {
        manager.stopMonitoring()
        Task { [audioQualityManager] in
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
        launchAtLoginManager: LaunchAtLoginManager
    ) {
        let rootView = PreferencesView(
            settings: settings,
            manager: manager,
            audioQualityManager: audioQualityManager,
            launchAtLoginManager: launchAtLoginManager
        )
        let hostingController = NSHostingController(rootView: rootView)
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
