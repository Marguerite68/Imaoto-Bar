import CoreAudio
import AppKit
import SwiftUI

@main @MainActor
struct NotchHarness {
    static func main() {
        if CommandLine.arguments.contains("--quality-dismissal-only") {
            _ = NSApplication.shared
            testQualityDismissal()
            return
        }
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        testQualityDismissal()
        let screen = CGRect(x: -1470, y: 120, width: 1470, height: 956)
        let left = CGRect(x: -1470, y: 1044, width: 646, height: 32)
        let right = CGRect(x: -645, y: 1044, width: 645, height: 32)
        precondition(NotchLayout(screen: screen, top: 0, left: nil, right: nil) == nil)
        let sample = NotchLayout(screen: screen, top: 32, left: left, right: right)!
        precondition(sample.camera == CGRect(x: -824, y: 1044, width: 179, height: 32))
        precondition(sample.panel.midX == sample.camera.midX && sample.panel.maxY == screen.maxY)
        let cover = sample.compactCover(hovering: false)
        for step in 0...100 {
            let progress = CGFloat(step) / 100
            let moving = NotchArtworkMotion.frame(compact: cover, expanded: sample.expandedCover, progress: progress)
            let shape = sample.outline(expansion: progress)
            for x in [moving.minX + 0.1, moving.maxX - 0.1] {
                for y in [moving.minY + 0.1, moving.maxY - 0.1] {
                    precondition(shape.contains(CGPoint(x: x, y: y)), "artwork leaves the notch at \(progress)")
                }
            }
            precondition((0...1).contains(NotchArtworkMotion.haze(progress)))
        }
        precondition(NotchArtworkMotion.haze(0) == 0 && NotchArtworkMotion.haze(1) == 0)
        precondition(NotchArtworkMotion.haze(0.5) == 1)
        precondition(NotchArtworkMotion.frame(compact: cover, expanded: sample.expandedCover, progress: -0.1) == cover)
        precondition(NotchArtworkMotion.frame(compact: cover, expanded: sample.expandedCover, progress: 1.1) == sample.expandedCover)
        print("PASS: artwork motion stays inside the notch, defocuses in transit and clamps spring overshoot")
        let edgeX = (sample.panel.width - sample.camera.width) / 2 - sample.wing
        precondition(sample.outline(expansion: 0).boundingBoxOfPath.height == sample.camera.height + 1)
        precondition(cover.minX - edgeX == 5 && cover.minY == 5 && sample.compactHeight - cover.maxY == 5)
        precondition(cover.width == cover.height && cover.width == 23)
        let hover = sample.compactCover(hovering: true)
        let hoverBounds = sample.outline(expansion: NotchLayout.hoverExpansion).boundingBoxOfPath
        precondition(sample.compactPanel.height >= hoverBounds.height)
        precondition(abs(hoverBounds.maxY - hover.maxY - hover.minY) < 0.001)
        precondition(sample.wing == 33 && sample.camera.width + 2 * sample.wing == 245)
        precondition(hover.maxX < (sample.panel.width - sample.camera.width) / 2)
        precondition(sample.panel.width - cover.midX - SpectrumBars.width / 2 >
                     (sample.panel.width + sample.camera.width) / 2)
        for t in stride(from: CGFloat(0), through: 1.05, by: 0.05) {
            let bounds = sample.outline(expansion: t).boundingBoxOfPath
            precondition(abs(bounds.midX - sample.panel.width / 2) < 0.001)
            precondition(abs(bounds.minY) < 0.001 && bounds.maxY <= sample.panel.height)
        }
        for expansion in [0, NotchLayout.hoverExpansion, 0.5, 1, 1.05] {
            let outline = sample.outline(expansion: expansion)
            var curves = 0
            var current = CGPoint.zero
            var tangent = CGVector.zero
            outline.applyWithBlock { element in
                let points = element.pointee.points
                switch element.pointee.type {
                case .moveToPoint, .addLineToPoint:
                    current = points[0]
                case .addCurveToPoint:
                    if curves.isMultiple(of: 2) {
                        precondition((current.x == points[0].x && current.x == points[1].x) ||
                                     (current.y == points[0].y && current.y == points[1].y))
                        tangent = CGVector(dx: points[2].x - points[1].x, dy: points[2].y - points[1].y)
                    } else {
                        precondition(abs(points[0].x - current.x - tangent.dx) < 0.001)
                        precondition(abs(points[0].y - current.y - tangent.dy) < 0.001)
                        precondition((points[2].x == points[0].x && points[2].x == points[1].x) ||
                                     (points[2].y == points[0].y && points[2].y == points[1].y))
                    }
                    current = points[2]
                    curves += 1
                default: break
                }
            }
            precondition(curves == 8)
        }
        print("PASS: continuous shoulder and bottom corner joins through hover, expansion and overshoot")
        let expanded = sample.outline(expansion: 1).boundingBoxOfPath
        precondition(sample.expandedCover.minY > sample.camera.height)
        precondition(expanded.contains(sample.metadata) && expanded.contains(sample.expandedCover))
        precondition(sample.expandedCover.maxX + 18 == sample.metadata.minX)
        precondition(sample.expandedCover.midY == sample.metadata.midY)
        let hires = VerifiedAudioQuality(tier: .hiResLossless, sampleRate: 192000,
                                         bitDepth: 24, bitRate: nil, evidenceDescription: "", providerIdentifier: "test")
        let atmos = VerifiedAudioQuality(tier: .dolbyAtmos, sampleRate: nil, bitDepth: nil,
                                         bitRate: nil, evidenceDescription: "Dolby Atmos", providerIdentifier: "test")
        precondition(atmos.displaySummary == nil)
        precondition(hires.displaySummary == "24-bit · 192 kHz")
        var width = sample.camera.width
        for step in 0...20 {
            let bounds = sample.outline(expansion: 0, presence: CGFloat(step) / 20).boundingBoxOfPath
            precondition(abs(bounds.midX - sample.panel.width / 2) < 0.001)
            precondition(step == 0 ? abs(bounds.width - width) < 0.001 : bounds.width > width)
            width = bounds.width
        }
        testCoverTurn()
        testTint()
        testCapsule()
        testSpectrum()
        testSpectrumSession()
        let suite = "NotchTest-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: defaults)
        precondition(settings.presentationMode == .classic)
        settings.presentationMode = .immersive
        precondition(AppSettings(defaults: defaults).presentationMode == .immersive)
        print("PASS: notch geometry, fallback and preference persistence")
        testDisplays(settings, defaults: defaults, qualityValue: hires)
        guard let layout = NotchLayout.current else {
            print("SKIP: no physical notch")
            return
        }
        let provider = IdleProvider()
        let manager = NowPlayingManager(provider: provider, writeFavorite: { _, _ in true })
        settings.audioQualityRecognitionEnabled = true
        let quality = AudioQualityManager(mediaManager: manager, settings: settings,
                                          provider: TestQualityProvider(quality: hires),
                                          isAccessibilityTrusted: { true })
        let track = MediaInfo(id: "test", title: "A long title for the expanded notch layout",
                              artist: "ImaotoBar", album: "A sample album",
                              artworkURL: URL(fileURLWithPath: "Resources/Assets/AppIconArtwork.png"),
                              application: .appleMusic, playbackState: .playing, isFavorite: false)
        provider.onMediaChanged?(track)
        // Only activation of this process is a failure. The user may switch
        // other apps while the multi-second desktop test is running.
        let activated = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: app, queue: .main
        ) { _ in preconditionFailure("test panel activated the application") }
        defer { NotificationCenter.default.removeObserver(activated) }
        weak var released: NotchPanel?
        autoreleasepool {
            var captures = 0
            let spectrum = SpectrumSession(resolve: { _ in 123 }) { _, frame in
                captures += 1
                frame([0.2, 0.5, 0.7, 0.6, 0.1])
                try await Task.sleep(for: .seconds(30))
            }
            let panel = NotchPanel(layout: layout, manager: manager, settings: settings, quality: quality,
                                   spectrum: spectrum)
            released = panel
            panel.present()
            func settle(_ seconds: TimeInterval) {
                RunLoop.current.run(until: Date().addingTimeInterval(seconds))
            }
            @MainActor func hits(_ x: CGFloat, _ depth: CGFloat) -> Bool {
                let point = NSPoint(x: layout.camera.midX + x, y: layout.panel.maxY - depth)
                return NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: 0) == panel.windowNumber
            }
            @MainActor func peakBrightness(in rect: CGRect) -> CGFloat {
                var peak: CGFloat = 0
                let view = panel.contentView!
                let image = view.bitmapImageRepForCachingDisplay(in: rect)!
                view.cacheDisplay(in: rect, to: image)
                for y in 0..<image.pixelsHigh {
                    for x in 0..<image.pixelsWide {
                        if let color = image.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) {
                            peak = max(peak, color.redComponent * color.alphaComponent)
                        }
                    }
                }
                return peak
            }
            @MainActor func hasVisibleContent(in rect: CGRect) -> Bool {
                peakBrightness(in: rect) > 0.15
            }
            let edge = layout.camera.width / 2 + layout.wing - 4
            if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                precondition(!hits(edge, 15), "wings appeared before animation")
            }
            settle(0.5)
            precondition(hits(edge, 15))
            let rightWing = CGRect(x: panel.frame.width / 2 + layout.camera.width / 2,
                                   y: 0, width: layout.wing, height: panel.frame.height)
            precondition(quality.quality == hires)
            precondition(captures == 1 && spectrum.meter.levels[2] == 0.7)
            let bars = CGRect(x: rightWing.midX - SpectrumBars.width / 2,
                              y: panel.frame.height - layout.compactHeight / 2 - 9,
                              width: SpectrumBars.width, height: 18)
            precondition(hasVisibleContent(in: bars), "missing right spectrum")
            spectrum.meter.update([])
            settle(0.24)
            precondition(hasVisibleContent(in: bars), "silent playback must retain the five dots")
            provider.onMediaChanged?(track.replacingPlaybackState(with: .paused))
            settle(0.24)
            precondition(hasVisibleContent(in: rightWing), "pause indicator missing")
            precondition(spectrum.meter.levels.allSatisfy { $0 == 0 })
            provider.onMediaChanged?(track)
            settle(0.15)
            precondition(captures == 2)
            print("camera", layout.camera, "panel", panel.frame)
            precondition(panel.frame == layout.compactPanel, "expected \(layout.compactPanel), got \(panel.frame)")
            let wing = layout.camera.width / 2 + 20
            precondition(hits(-wing, 15) && hits(wing, 15), "wing unavailable")
            precondition(!hits(0, 90), "collapsed panel intercepts clicks")
            let click = NSEvent.mouseEvent(with: .leftMouseDown,
                location: NSPoint(x: panel.frame.width / 2 - wing, y: panel.frame.height - 15),
                modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: panel.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
            panel.sendEvent(click)
            settle(0.09)
            panel.sendEvent(click)
            settle(0.06)
            panel.sendEvent(click)
            settle(0.65)
            precondition(hits(0, 90), "expanded center unavailable")
            precondition(!hits(222, 90), "expanded window extends past shoulders")
            let top = CGRect(x: 0, y: panel.frame.height - layout.compactHeight,
                             width: panel.frame.width, height: layout.compactHeight)
            precondition(!hasVisibleContent(in: top), "quality badge remains in expanded strip")
            precondition(spectrum.meter.levels.allSatisfy { $0 == 0 })
            let rowX = layout.metadata.minX - (layout.panel.width - panel.frame.width) / 2
            let badgeRect = CGRect(x: rowX, y: 35, width: 45, height: 16)
            let badge = peakBrightness(in: badgeRect)
            let summary = peakBrightness(in: badgeRect.offsetBy(dx: 54, dy: 0))
            precondition(badge > 0.15 && summary > 0.15, "missing native badge or adjacent summary")
            precondition(abs(badge - summary) < 0.15, "inconsistent quality row brightness")
            @MainActor func metadataImage() -> Data {
                let rect = CGRect(x: rowX, y: 20, width: layout.metadata.width, height: 100)
                let view = panel.contentView!
                let image = view.bitmapImageRepForCachingDisplay(in: rect)!
                view.cacheDisplay(in: rect, to: image)
                return image.representation(using: .png, properties: [:])!
            }
            settings.language = .simplifiedChinese
            settle(0.15)
            guard let star = panel.favoriteArea else { fatalError("missing favorite button") }
            precondition(star.bounds.width >= 22 && star.bounds.height >= 20)
            let starClick = NSEvent.mouseEvent(with: .leftMouseDown,
                location: star.convert(NSPoint(x: star.bounds.midX, y: star.bounds.midY), to: nil),
                modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: panel.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
            panel.sendEvent(starClick)
            settle(0.4)
            precondition(manager.mediaInfo?.isFavorite == true && manager.favoritePulse == 1)
            panel.sendEvent(starClick)
            settle(0.55)
            precondition(manager.mediaInfo?.isFavorite == false && manager.favoritePulse == 1)
            precondition(panel.frame == layout.expandedPanel)
            let chinese = metadataImage()
            let currentTrack = manager.mediaInfo
            settings.language = .english
            settle(0.15)
            precondition(metadataImage() != chinese, "language change must redraw metadata without playback events")
            precondition(manager.mediaInfo == currentTrack && panel.frame == layout.expandedPanel)
            provider.onMediaChanged?(MediaInfo(id: "next", title: "Next", artist: nil, album: nil,
                                                application: .spotify, playbackState: .paused))
            settle(0.3)
            precondition(hits(0, 90) && panel.frame == layout.expandedPanel)
            precondition(!hasVisibleContent(in: top), "expanded top strip should remain black after a track change")
            precondition(hasVisibleContent(in: CGRect(x: 0, y: 0, width: panel.frame.width, height: 140)),
                         "expanded details missing")
            guard let button = panel.infoButton else { fatalError("missing explanation button") }
            let question = NSEvent.mouseEvent(with: .leftMouseDown,
                location: button.convert(NSPoint(x: button.bounds.midX, y: button.bounds.midY), to: nil),
                modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: panel.windowNumber, context: nil, eventNumber: 2, clickCount: 1, pressure: 1)!
            panel.sendEvent(question)
            settle(0.35)
            precondition(button.popoverWindow?.isVisible == true && panel.frame == layout.expandedPanel)
            precondition(!app.isActive && !panel.isKeyWindow, "question button took focus")
            let popoverWindow = button.popoverWindow
            settings.language = .japanese
            settle(0.15)
            precondition(button.language == .japanese && button.popoverWindow === popoverWindow)
            let explanationHost = popoverWindow?.contentViewController as? NSHostingController<QualityExplanationView>
            precondition(explanationHost?.rootView.language == .japanese, "open explanation must follow language changes")
            precondition(manager.mediaInfo?.id == "next", "language update must not require a track change")
            print("PASS: expanded metadata and open explanation follow language changes without playback events")

            panel.sendEvent(question)
            settle(0.3)
            precondition(button.popoverWindow == nil && panel.frame == layout.expandedPanel)
            panel.sendEvent(question)
            settle(0.3)
            panel.sendEvent(click)
            settle(0.65)
            precondition(button.popoverWindow == nil)
            precondition(panel.frame == layout.compactPanel)
            precondition(hasVisibleContent(in: rightWing), "pause indicator missing after collapse")
            precondition(!hits(0, 90) && !panel.isKeyWindow)
            panel.setExpanded(true)
            settle(0.65)
            guard let hideButton = panel.infoButton else { fatalError("missing unsupported-source explanation") }
            hideButton.toggleExplanation()
            settle(0.3)
            let hideHost = hideButton.popoverWindow?.contentViewController as? NSHostingController<QualityExplanationView>
            guard let hideAction = hideHost?.rootView.hideUnsupportedDetails else { fatalError("missing hide action") }
            hideAction()
            settle(0.3)
            precondition(hideButton.popoverWindow == nil && hideButton.window == nil)
            precondition(settings.hideUnsupportedQualityDetails && settings.audioQualityRecognitionEnabled)
            precondition(AppSettings(defaults: defaults).hideUnsupportedQualityDetails)
            precondition(settings.showsQualityDetails(for: .appleMusic))
            settings.hideUnsupportedQualityDetails = false
            settle(0.2)
            precondition(panel.infoButton?.window === panel)
            print("PASS: unsupported-source dismissal closes the explanation and persists without disabling detection")
            panel.orderOut(nil)
        }
        precondition(released == nil)
        precondition(!app.isActive, "notch took foreground focus")
        provider.onMediaChanged?(nil)
        var starts = 0
        let startup = SpectrumSession(resolve: { _ in 123 }) { _, publish in
            publish([0.2, 0.4, 0.7, 0.3, 0.1])
            starts += 1
            try await Task.sleep(for: .seconds(30))
        }
        let controller = StatusBarController(manager: manager, settings: settings,
                                             audioQualityManager: quality,
                                             launchAtLoginManager: LaunchAtLoginManager(), spectrumSession: startup)
        withExtendedLifetime(controller) {
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
            provider.onMediaChanged?(track)
            RunLoop.current.run(until: Date().addingTimeInterval(0.5))
            precondition(starts == 1, "first playing event must start spectrum without a second notification")
            let connected = ImmersiveDisplay.connected
            if connected.count > 1 {
                @MainActor func visiblePanels() -> [NotchPanel] {
                    app.windows.compactMap { $0 as? NotchPanel }.filter { $0.isVisible }
                }
                for display in connected {
                    guard let panel = visiblePanels().first(where: { $0.layout == display.layout }) else {
                        preconditionFailure("Missing display panel")
                    }
                    precondition(panel.frame.midX == display.layout.panel.midX &&
                                 panel.frame.maxY == display.layout.panel.maxY, "panel must stay at the screen top")
                    if display.layout.transparent {
                        let item = NSStatusBar.system.statusItem(withLength: 0)
                        let modes: [NSAppearance.Name] = [.aqua, .darkAqua]
                        precondition(panel.effectiveAppearance.bestMatch(from: modes) ==
                                     item.button?.effectiveAppearance.bestMatch(from: modes))
                        NSStatusBar.system.removeStatusItem(item)
                    }
                    let hit = NSPoint(x: display.layout.camera.minX - 15, y: display.layout.camera.midY)
                    precondition(NSWindow.windowNumber(at: hit, belowWindowWithWindowNumber: 0) == panel.windowNumber)
                }
                settings.disabledDisplays = [connected[0].id]
                RunLoop.current.run(until: Date().addingTimeInterval(0.3))
                precondition(visiblePanels().count == connected.count - 1)
                precondition(visiblePanels().allSatisfy { $0.layout != connected[0].layout })
                precondition(starts == 1 && startup.meter.levels[2] == 0.7)
                settings.disabledDisplays = []
                RunLoop.current.run(until: Date().addingTimeInterval(0.5))
                precondition(visiblePanels().count == connected.count && starts == 1)
                print("PASS: live display placement, hit testing and independent toggles on \(connected.count) screens")
            }
            for _ in 0..<3 {
                let panels = app.windows.compactMap { $0 as? NotchPanel }.filter { $0.isVisible }
                precondition(panels.count == ImmersiveDisplay.connected.count)
                panels[0].setExpanded(true)
                let menu = controller.makeContextMenu()
                precondition(menu.items[0].title == L10n.text(.classic) && menu.items[1].title == L10n.text(.immersive))
                precondition(menu.items[1].state == .on && menu.items[0].state == .off)
                menu.performActionForItem(at: 0)
                precondition(settings.presentationMode == .classic)
                precondition(panels[0].isVisible && !panels[0].isPresenting)
                RunLoop.current.run(until: Date().addingTimeInterval(0.08))
                precondition(startup.meter.levels[2] == 0.7)
                let classicMenu = controller.makeContextMenu()
                precondition(classicMenu.items[0].state == .on)
                classicMenu.performActionForItem(at: 1)
                precondition(settings.presentationMode == .immersive)
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.5))
            provider.onMediaChanged?(nil)
            RunLoop.current.run(until: Date().addingTimeInterval(0.55))
            precondition(!app.windows.contains { $0 is NotchPanel && $0.isVisible })
            provider.onMediaChanged?(track)
            RunLoop.current.run(until: Date().addingTimeInterval(0.5))
            precondition(app.windows.filter { $0 is NotchPanel && $0.isVisible }.count == ImmersiveDisplay.connected.count)
            provider.onMediaChanged?(track.replacingPlaybackState(with: .stopped))
            RunLoop.current.run(until: Date().addingTimeInterval(0.55))
            precondition(!app.windows.contains { $0 is NotchPanel && $0.isVisible })
            provider.onMediaChanged?(track)
            RunLoop.current.run(until: Date().addingTimeInterval(0.5))
            settings.presentationMode = .classic
            RunLoop.current.run(until: Date().addingTimeInterval(0.55))
            precondition(!app.windows.contains { $0 is NotchPanel && $0.isVisible })
        }
        print("PASS: repeated toolbar and notch transitions")
        print("PASS: notch window placement, hit regions, reversal, focus and release")
    }
}

@MainActor
final class IdleProvider: MediaProvider {
    let identifier = "notch-test"
    var onMediaChanged: ((MediaInfo?) -> Void)?
    var onIssuesChanged: (([MediaSource: MediaIssue]) -> Void)?
    func startMonitoring() {}
    func stopMonitoring() {}
}

struct TestQualityProvider: AudioQualityProvider {
    let identifier = "notch-quality-test"
    let quality: VerifiedAudioQuality

    func currentQuality(for mediaInfo: MediaInfo) async -> AudioQualityProviderResult {
        .verified(quality)
    }
}
