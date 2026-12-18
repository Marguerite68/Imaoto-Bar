import CoreAudio
import AppKit

@main @MainActor
struct NotchHarness {
    static func testSpectrum() {
        let analyzer = SpectrumAnalyzer(rate: 48000)!
        let silence = [Float](repeating: 0, count: SpectrumRing.count)
        precondition(analyzer.levels(left: silence, right: silence).allSatisfy { $0 == 0 })
        for (band, bin) in [2, 7, 20, 60, 200].enumerated() {
            let tone = silence.indices.map { Float(sin(2 * Double.pi * Double(bin * $0) / 1024)) * 0.1 }
            let levels = analyzer.levels(left: silence, right: tone)
            precondition(levels[band] > 0.5 && levels.max() == levels[band])
        }
        let ring = SpectrumRing()
        var interleaved = (0..<1200).flatMap { [Float($0), -Float($0)] }
        interleaved.withUnsafeMutableBytes { bytes in
            var list = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer(
                mNumberChannels: 2, mDataByteSize: UInt32(bytes.count), mData: bytes.baseAddress))
            ring.append(&list)
        }
        var l = silence, r = silence
        precondition(ring.read(left: &l, right: &r))
        precondition(l.first == 176 && r.last == -1199)
        precondition(!ring.read(left: &l, right: &r))
        print("PASS: stereo ring wrap, stale frames, silence and five frequency bands")
    }

    static func testSpectrumSession() {
        let events = NotificationCenter()
        var attempts: [pid_t] = []
        var pid: pid_t = 100
        var publish: (@MainActor ([CGFloat]) -> Void)?
        let signal: [CGFloat] = [0.1, 0.2, 0.4, 0.3, 0.1]
        let session = SpectrumSession(workspace: events, resolve: { _ in pid }) { id, frame in
            attempts.append(id)
            switch attempts.count {
            case 1: throw CocoaError(.fileReadNoPermission)
            case 2: throw SpectrumInterruption.outputChanged
            default:
                publish = frame
                frame(signal)
                try await Task.sleep(for: .seconds(10))
            }
        }
        func settle(_ delay: TimeInterval = 0.12) {
            RunLoop.current.run(until: Date().addingTimeInterval(delay))
        }
        session.select(.appleMusic)
        settle(0.4)
        precondition(session.issue == .unavailable && attempts == [100])
        session.retry()
        settle(0.5)
        precondition(attempts == [100, 100, 100] && session.meter.levels == signal)
        publish?([])
        precondition(session.issue == .silent && session.meter.levels.allSatisfy { $0 == 0 })
        publish?(signal)
        precondition(session.issue == nil)
        let stale = publish
        events.post(name: NSWorkspace.willSleepNotification, object: nil)
        settle()
        precondition(session.meter.levels.allSatisfy { $0 == 0 })
        pid = 101
        events.post(name: NSWorkspace.didWakeNotification, object: nil)
        settle()
        precondition(attempts.last == 101 && session.meter.levels == signal)
        stale?([])
        precondition(session.issue == nil && session.meter.levels == signal)
        pid = 102
        session.select(.spotify)
        settle()
        precondition(attempts.last == 102 && attempts.count == 5)
        session.select(nil)
        settle()
        precondition(session.meter.levels.allSatisfy { $0 == 0 })
        print("PASS: capture failure, retry, output change, silence, sleep, new PID, stale frames and stop")
    }

    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let screen = CGRect(x: -1470, y: 120, width: 1470, height: 956)
        let left = CGRect(x: -1470, y: 1044, width: 646, height: 32)
        let right = CGRect(x: -645, y: 1044, width: 645, height: 32)
        precondition(NotchLayout(screen: screen, top: 0, left: nil, right: nil) == nil)
        let sample = NotchLayout(screen: screen, top: 32, left: left, right: right)!
        precondition(sample.camera == CGRect(x: -824, y: 1044, width: 179, height: 32))
        precondition(sample.panel.midX == sample.camera.midX && sample.panel.maxY == screen.maxY)
        let cover = sample.compactCover(hovering: false)
        let edgeX = (sample.panel.width - sample.camera.width) / 2 - sample.wing
        precondition(sample.outline(expansion: 0).boundingBoxOfPath.height == sample.camera.height + 1)
        precondition(cover.minX - edgeX == 5 && cover.minY == 5 && sample.compactHeight - cover.maxY == 5)
        precondition(cover.width == cover.height && cover.width == 23)
        let hover = sample.compactCover(hovering: true)
        let hoverBounds = sample.outline(expansion: NotchLayout.hoverExpansion).boundingBoxOfPath
        precondition(sample.compactPanel.height >= hoverBounds.height)
        precondition(abs(hoverBounds.maxY - hover.maxY - hover.minY) < 0.001)
        precondition(hover.maxX + sample.coverInset + SpectrumBars.width < (sample.panel.width - sample.camera.width) / 2)
        for t in stride(from: CGFloat(0), through: 1.05, by: 0.05) {
            let bounds = sample.outline(expansion: t).boundingBoxOfPath
            precondition(abs(bounds.midX - sample.panel.width / 2) < 0.001)
            precondition(abs(bounds.minY) < 0.001 && bounds.maxY <= sample.panel.height)
        }
        let expanded = sample.outline(expansion: 1).boundingBoxOfPath
        precondition(sample.expandedCover.minY > sample.camera.height)
        precondition(expanded.contains(sample.metadata) && expanded.contains(sample.expandedCover))
        precondition(sample.expandedCover.maxX + 18 == sample.metadata.minX)
        precondition(sample.expandedCover.midY == sample.metadata.midY)
        let hires = VerifiedAudioQuality(tier: .hiResLossless, sampleRate: 192000,
                                         bitDepth: 24, bitRate: nil, evidenceDescription: "", providerIdentifier: "test")
        precondition(hires.displaySummary == "24-bit · 192 kHz")
        var width = sample.camera.width
        for step in 0...20 {
            let bounds = sample.outline(expansion: 0, presence: CGFloat(step) / 20).boundingBoxOfPath
            precondition(abs(bounds.midX - sample.panel.width / 2) < 0.001)
            precondition(step == 0 ? abs(bounds.width - width) < 0.001 : bounds.width > width)
            width = bounds.width
        }
        testSpectrum()
        testSpectrumSession()
        let suite = "NotchTest-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: defaults)
        precondition(settings.presentationMode == .toolbar)
        settings.presentationMode = .notch
        precondition(AppSettings(defaults: defaults).presentationMode == .notch)
        print("PASS: notch geometry, fallback and preference persistence")
        guard let layout = NotchLayout.current else {
            print("SKIP: no physical notch")
            return
        }
        let provider = IdleProvider()
        let manager = NowPlayingManager(provider: provider)
        settings.audioQualityRecognitionEnabled = true
        let quality = AudioQualityManager(mediaManager: manager, settings: settings,
                                          provider: TestQualityProvider(quality: hires),
                                          isAccessibilityTrusted: { true })
        let track = MediaInfo(id: "test", title: "A long title for the expanded notch layout",
                              artist: "ImaotoBar", album: "A sample album",
                              application: .appleMusic, playbackState: .playing)
        precondition(!settings.spectrumEnabled)
        provider.onMediaChanged?(track)
        let focus = NSWorkspace.shared.frontmostApplication?.processIdentifier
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
            @MainActor func hasVisibleContent(in rect: CGRect) -> Bool {
                let view = panel.contentView!
                let image = view.bitmapImageRepForCachingDisplay(in: rect)!
                view.cacheDisplay(in: rect, to: image)
                for y in 0..<image.pixelsHigh {
                    for x in 0..<image.pixelsWide {
                        if let color = image.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB),
                           color.alphaComponent > 0.5 && color.redComponent > 0.15 { return true }
                    }
                }
                return false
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
            let nativeBadge = AudioQualityBadgeAsset.image(for: hires.tier)
            precondition(hasVisibleContent(in: rightWing) == (nativeBadge != nil),
                         "compact badge must use the Music template only")
            precondition(captures == 0)
            settings.spectrumEnabled = true
            settle(0.15)
            precondition(captures == 1 && spectrum.meter.levels[2] == 0.7)
            let bars = CGRect(x: layout.compactCover(hovering: false).maxX + layout.coverInset
                              - (layout.panel.width - panel.frame.width) / 2,
                              y: panel.frame.height - layout.compactHeight / 2 - 9,
                              width: SpectrumBars.width, height: 18)
            precondition(hasVisibleContent(in: bars), "spectrum has samples but rendered no bars")
            provider.onMediaChanged?(track.replacingPlaybackState(with: .paused))
            settle(0.22)
            precondition(!hasVisibleContent(in: bars), "spectrum must clear on pause")
            precondition(spectrum.meter.levels.allSatisfy { $0 == 0 })
            provider.onMediaChanged?(track)
            settle(0.15)
            precondition(captures == 2)
            settings.spectrumEnabled = false
            settle(0.22)
            precondition(!hasVisibleContent(in: bars), "spectrum must clear when disabled")
            precondition(spectrum.meter.levels.allSatisfy { $0 == 0 })
            settings.spectrumEnabled = true
            settle(0.15)
            precondition(captures == 3)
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
            precondition(hasVisibleContent(in: badgeRect), "missing expanded quality badge")
            precondition(hasVisibleContent(in: badgeRect.offsetBy(dx: 54, dy: 0)), "missing adjacent quality summary")
            settings.spectrumEnabled = false
            provider.onMediaChanged?(MediaInfo(id: "next", title: "Next", artist: nil, album: nil,
                                                application: .spotify, playbackState: .paused))
            settle(0.3)
            precondition(hits(0, 90) && panel.frame == layout.expandedPanel)
            precondition(!hasVisibleContent(in: top), "expanded top strip should remain black after a track change")
            precondition(hasVisibleContent(in: CGRect(x: 0, y: 0, width: panel.frame.width, height: 140)),
                         "expanded details missing")
            panel.sendEvent(click)
            settle(0.65)
            precondition(panel.frame == layout.compactPanel)
            precondition(hasVisibleContent(in: rightWing), "pause indicator missing after collapse")
            precondition(!hits(0, 90) && !panel.isKeyWindow)
            panel.orderOut(nil)
        }
        precondition(released == nil)
        precondition(focus == NSWorkspace.shared.frontmostApplication?.processIdentifier)
        provider.onMediaChanged?(nil)
        settings.spectrumEnabled = true
        var starts = 0
        let startup = SpectrumSession(resolve: { _ in 123 }) { _, _ in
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
            settings.spectrumEnabled = false
            for _ in 0..<3 {
                let panels = app.windows.compactMap { $0 as? NotchPanel }.filter { $0.isVisible }
                precondition(panels.count == 1)
                panels[0].setExpanded(true)
                settings.presentationMode = .toolbar
                precondition(panels[0].isVisible && !panels[0].isPresenting)
                RunLoop.current.run(until: Date().addingTimeInterval(0.08))
                settings.presentationMode = .notch
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.5))
            provider.onMediaChanged?(nil)
            RunLoop.current.run(until: Date().addingTimeInterval(0.55))
            precondition(!app.windows.contains { $0 is NotchPanel && $0.isVisible })
            provider.onMediaChanged?(track)
            RunLoop.current.run(until: Date().addingTimeInterval(0.5))
            precondition(app.windows.filter { $0 is NotchPanel && $0.isVisible }.count == 1)
            provider.onMediaChanged?(track.replacingPlaybackState(with: .stopped))
            RunLoop.current.run(until: Date().addingTimeInterval(0.55))
            precondition(!app.windows.contains { $0 is NotchPanel && $0.isVisible })
            provider.onMediaChanged?(track)
            RunLoop.current.run(until: Date().addingTimeInterval(0.5))
            settings.presentationMode = .toolbar
            RunLoop.current.run(until: Date().addingTimeInterval(0.55))
            precondition(!app.windows.contains { $0 is NotchPanel && $0.isVisible })
        }
        print("PASS: repeated toolbar and notch transitions")
        print("PASS: notch window placement, hit regions, reversal, focus and release")
    }
}

@MainActor
private final class IdleProvider: MediaProvider {
    let identifier = "notch-test"
    var onMediaChanged: ((MediaInfo?) -> Void)?
    var onIssuesChanged: (([MediaSource: MediaIssue]) -> Void)?
    func startMonitoring() {}
    func stopMonitoring() {}
}

private struct TestQualityProvider: AudioQualityProvider {
    let identifier = "notch-quality-test"
    let quality: VerifiedAudioQuality

    func currentQuality(for mediaInfo: MediaInfo) async -> AudioQualityProviderResult {
        .verified(quality)
    }
}
