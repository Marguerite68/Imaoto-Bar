import AppKit
import SwiftUI

struct PreferencesView: View {
    static let contentSize = NSSize(width: 540, height: 580)

    @ObservedObject var settings: AppSettings
    @ObservedObject var manager: NowPlayingManager
    @ObservedObject var audioQualityManager: AudioQualityManager
    @ObservedObject var launchAtLoginManager: LaunchAtLoginManager
    @State private var applications = Self.installedApplications()

    private static func installedApplications() -> [MediaSource: URL] {
        var result: [MediaSource: URL] = [:]
        for source in MediaSource.allCases {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: source.bundleIdentifier),
               FileManager.default.fileExists(atPath: url.path) {
                result[source] = url
            }
        }
        return result
    }

    @State private var selectedTab: PreferencesTab = .display

    var body: some View {
        Group {
            switch selectedTab {
            case .display:
                DisplayPreferencesView(settings: settings, manager: manager,
                                       audioQualityManager: audioQualityManager,
                                       hasPlayers: !applications.isEmpty)
            case .general:
                GeneralPreferencesView(issues: manager.issues, settings: settings,
                                       launchAtLoginManager: launchAtLoginManager,
                                       audioQualityManager: audioQualityManager,
                                       applications: applications)
            case .about:
                AboutPreferencesView()
                    .padding(20)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            applications = Self.installedApplications()
        }
        .toggleStyle(.switch)
        .frame(width: Self.contentSize.width, height: Self.contentSize.height)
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
