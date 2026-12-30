import CoreAudio
import AppKit
import SwiftUI

@main @MainActor
struct NotchHarness {
    static func testSpectrum() {
        let analyzer = StereoSpectrumAnalyzer(rate: 48000)!
        let silence = [Float](repeating: 0, count: SpectrumRing.count)
        precondition(analyzer.levels(left: silence, right: silence, dt: 0.04).allSatisfy { $0 == 0 })
        for (band, bin) in [(0, 2), (0, 4), (1, 14), (2, 40), (3, 120), (4, 400)] {
            let tone = silence.indices.map { Float(sin(2 * Double.pi * Double(bin * $0) / Double(SpectrumRing.count))) * 0.1 }
            let levels = analyzer.levels(left: silence, right: tone, dt: 0.04)
            precondition(levels.count == 5 && levels[band] > 0.5 && levels.max() == levels[band])
            let opposed = analyzer.levels(left: tone, right: tone.map { -$0 }, dt: 0.04)
            precondition(opposed[band] > 0 && opposed.max() == opposed[band])
            precondition(analyzer.levels(left: silence, right: silence, dt: 0.04).allSatisfy { $0 == 0 })
        }
        let follower = CapsuleSpringFollower(count: 5)
        let targets = [0.9, 0.7, 0.5, 0.3, 0.1]
        follower.step(targets: targets, dt: 1.0 / 60)
        precondition(follower.positions[0] > 0 && follower.positions[0] < targets[0])
        for _ in 0..<60 { follower.step(targets: targets, dt: 1.0 / 60) }
        precondition(follower.isSettled(targets: targets))
        let ring = SpectrumRing()
        var interleaved = (0..<(SpectrumRing.count + 176)).flatMap { [Float($0), -Float($0)] }
        interleaved.withUnsafeMutableBytes { bytes in
            var list = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer(
                mNumberChannels: 2, mDataByteSize: UInt32(bytes.count), mData: bytes.baseAddress))
            ring.append(&list)
        }
        var l = silence, r = silence
        precondition(ring.read(left: &l, right: &r))
        precondition(l.first == 176 && r.last == -Float(SpectrumRing.count + 175))
        precondition(!ring.read(left: &l, right: &r))
        print("PASS: stereo ring wrap, stale frames, silence and five frequency bands")
    }

    static func checkRoundBars(_ bars: CapsuleSpectrumHostView, spacing: CGFloat) {
        precondition(bars.fixedRoundBars && bars.capsuleWidth == 3 && bars.capsuleSpacing == spacing)
        let capsules = bars.layer!.sublayers!.first!.sublayers!
        precondition(capsules.count == 5 && capsules.allSatisfy { $0.bounds.width == 3 })
        for (i, bar) in capsules.enumerated() {
            precondition(bar.frame.minX == CGFloat(i) * (3 + spacing))
            let path = (bar.mask as! CAShapeLayer).path!
            precondition(path.boundingBoxOfPath == bar.bounds)
            for y in [CGFloat(0.1), bar.bounds.height - 0.1] {
                precondition(!path.contains(CGPoint(x: 0.1, y: y)))
                precondition(path.contains(CGPoint(x: bar.bounds.midX, y: y)))
            }
        }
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
        let icon = ClassicPlaybackIcon(frame: NSRect(x: 0, y: 0, width: ClassicPlaybackIcon.spectrumWidth, height: 16))
        let track = MediaInfo(id: "classic", title: "Classic", artist: "Test", album: "Test",
                              artworkURL: nil, application: .appleMusic, playbackState: .playing)
        let playing = StatusBarPresentation(mediaInfo: track, displayMode: .title)
        let paused = StatusBarPresentation(mediaInfo: track.replacingPlaybackState(with: .paused),
                                           displayMode: .title)
        icon.update(playing, spectrum: session)
        icon.layoutSubtreeIfNeeded()
        let bars = icon.subviews.compactMap { $0 as? CapsuleSpectrumHostView }.first!
        let symbol = icon.subviews.compactMap { $0 as? NSImageView }.first!
        precondition(bars.frame == icon.bounds && bars.capsuleCount == 5)
        checkRoundBars(bars, spacing: 1)
        session.select(playing.spectrumSource)
        settle(0.4)
        precondition(bars.isHidden && !symbol.isHidden && symbol.image != nil)
        precondition(session.issue == .unavailable && attempts == [100])
        session.retry()
        settle(0.5)
        precondition(attempts == [100, 100, 100] && session.meter.levels == signal)
        precondition(!bars.isHidden && symbol.isHidden && !bars.isPaused)
        icon.showFavoriteFeedback("star.fill")
        settle(0.25)
        precondition(bars.alphaValue == 0 && icon.subviews.last?.alphaValue == 1)
        icon.showFavoriteFeedback(nil)
        settle(0.25)
        precondition(bars.alphaValue == 1 && icon.subviews.last?.alphaValue == 0)
        publish?([])
        precondition(bars.isHidden && !symbol.isHidden)
        precondition(session.issue == .silent && session.meter.levels.allSatisfy { $0 == 0 })
        publish?(signal)
        precondition(session.issue == nil)
        precondition(!bars.isHidden && symbol.isHidden)
        // A mostly white app icon can legitimately fall back to labelColor.
        // Use a solid cover to exercise asynchronous tint recovery deterministically.
        let coverURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".png")
        defer { try? FileManager.default.removeItem(at: coverURL) }
        let cover = CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 256,
                              space: CGColorSpace(name: CGColorSpace.sRGB)!,
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        cover.setFillColor(red: 0.1, green: 0.3, blue: 0.9, alpha: 1)
        cover.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
        let png = NSBitmapImageRep(cgImage: cover.makeImage()!).representation(using: .png, properties: [:])!
        try! png.write(to: coverURL)
        let artwork = MediaInfo(id: "cover", title: "Cover", artist: nil, album: nil,
                                artworkURL: coverURL,
                                application: .appleMusic, playbackState: .playing)
        let covered = StatusBarPresentation(mediaInfo: artwork, displayMode: .title)
        icon.update(covered, spectrum: session)
        icon.update(playing, spectrum: session)
        settle()
        precondition(bars.texture == nil)
        icon.update(covered, spectrum: session)
        settle(0.4)
        precondition(bars.texture != nil || NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast)
        icon.update(paused, spectrum: session)
        precondition(paused.spectrumSource == nil && bars.isHidden && !symbol.isHidden)
        precondition(playing.statusItemLength == paused.statusItemLength)
        print("PASS: classic icon geometry, live levels, fallback, recovery and pause")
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

    static func testCoverTurn() {
        func track(_ id: String, _ album: String?, artwork: Bool = true) -> MediaInfo {
            MediaInfo(id: id, title: id, artist: id, album: album,
                      artworkURL: artwork ? URL(fileURLWithPath: "/" + id) : nil,
                      application: .appleMusic, playbackState: .playing)
        }
        let a = NSImage(size: NSSize(width: 32, height: 32))
        let b = NSImage(size: NSSize(width: 32, height: 32))
        var turn = CoverTurn()
        turn.begin(track("1", "A"), at: 0, reduceMotion: false)
        precondition(turn.started == nil)
        turn.resolve(a, generation: turn.generation, at: 0)
        turn.begin(track("2", " A "), at: 1, reduceMotion: false)
        precondition(turn.started == nil && turn.image === a)
        turn.resolve(b, generation: turn.generation, at: 1.1)
        precondition(turn.underlay === a && turn.image === b && turn.opacity(at: 1.2) < 1)
        turn.begin(track("3", "B"), at: 2, reduceMotion: false)
        precondition(turn.outgoing === b && turn.image == nil && turn.started == 2)
        turn.resolve(a, generation: turn.generation, at: 2.1)
        precondition(turn.fadeStarted == nil && turn.image === a)
        turn.begin(track("4", "C"), at: 3, reduceMotion: false)
        precondition(turn.progress(at: 3.3) > 0.5 && turn.image == nil)
        turn.resolve(b, generation: turn.generation, at: 3.3)
        precondition(turn.fadeStarted == 3.3 && turn.opacity(at: 3.5) == 1)
        turn.begin(track("5", nil, artwork: false), at: 4, reduceMotion: false)
        precondition(turn.started == 4 && turn.image == nil)
        turn.begin(track("6", nil, artwork: false), at: 5, reduceMotion: false)
        precondition(turn.started == nil)
        turn.begin(track("6", nil), at: 6, reduceMotion: false)
        turn.resolve(a, generation: turn.generation, at: 6.1)
        precondition(turn.started == nil && turn.fadeStarted == 6.1)
        turn.begin(track("7", nil), at: 7, reduceMotion: false)
        let stale = turn.generation
        turn.begin(track("8", "D"), at: 7.1, reduceMotion: false)
        turn.resolve(b, generation: stale, at: 7.2)
        precondition(turn.outgoing === a && turn.image == nil && turn.started == 7.1)
        turn.begin(track("9", nil, artwork: false), at: 8, reduceMotion: false)
        turn.begin(track("10", "E"), at: 9, reduceMotion: false)
        precondition(turn.started == 9 && turn.outgoing == nil)
        turn.begin(track("11", "F"), at: 10, reduceMotion: true)
        precondition(turn.started == nil)
        turn.resolve(a, generation: turn.generation, at: 10.1)
        turn.begin(track("12", "F", artwork: false), at: 11, reduceMotion: false)
        precondition(turn.started == nil && turn.image === a)
        turn.begin(track("12", "F"), at: 11.2, reduceMotion: false)
        turn.resolve(b, generation: turn.generation, at: 11.3)
        precondition(turn.started == nil && turn.underlay === a && turn.image === b)
        turn.begin(track("13", "G"), at: 12, reduceMotion: false)
        turn.begin(track("14", "G"), at: 12.1, reduceMotion: false)
        precondition(turn.started == 12 && turn.outgoing === b)
        precondition([0, 0.25, 0.5, 0.75, 1].map(CoverTurn.angle) == [0, 45, -90, -45, 0])
        var schedule = RefreshSchedule()
        let now = ContinuousClock.now
        schedule.success(MediaInfo(id: "a", title: "A", artist: nil, album: nil,
                                   artworkURL: URL(fileURLWithPath: "/a"), application: .appleMusic,
                                   playbackState: .playing), at: now)
        let missing = MediaInfo(id: "b", title: "B", artist: nil, album: nil,
                                application: .appleMusic, playbackState: .playing)
        schedule.signal()
        schedule.success(missing, at: now)
        precondition(schedule.deadline == now + .seconds(1))
        schedule.success(missing, at: now + .seconds(1))
        precondition(schedule.deadline == now + .seconds(11))
        print("PASS: album matching, early and late artwork, placeholders, rapid skips, reduced motion and one early Music retry")
    }

    static func testCapsule() {
        let frame = CGRect(x: 0, y: 0, width: 1600, height: 900)
        let long = String(repeating: "很长的歌名", count: 20)
        let image = MenuBarTemplateImageRenderer.textImage(text: long, font: NotchLayout.titleFont,
                                                          height: 17, maximumWidth: NotchLayout.maxTitleWidth)
        precondition(image.isTemplate && image.size.width == NotchLayout.maxTitleWidth)
        let fade = MenuBarTemplateImageRenderer.textImage(text: String(repeating: "█", count: 40),
            font: NotchLayout.titleFont, height: 17, maximumWidth: NotchLayout.maxTitleWidth)
        let pixels = NSBitmapImageRep(data: fade.tiffRepresentation!)!
        func peakAlpha(_ distance: Int) -> CGFloat {
            let scale = CGFloat(pixels.pixelsWide) / fade.size.width
            let x = pixels.pixelsWide - max(1, Int(CGFloat(distance) * scale))
            return (0..<pixels.pixelsHigh).map { pixels.colorAt(x: x, y: $0)!.alphaComponent }.max()!
        }
        precondition(peakAlpha(30) > 0.9 && (0.35...0.65).contains(peakAlpha(12)) && peakAlpha(1) < 0.1)
        for height: CGFloat in [22, 24, 25, 32, 37] {
            let layout = NotchLayout(transparentScreen: frame, menuHeight: height)!
            let short = NotchLayout.titleWidth("Loyal")
            precondition(layout.stripPanel(titleWidth: short).width < 120)
            precondition(layout.stripPanel(titleWidth: NotchLayout.titleWidth(long)).width == 220)
            for width in [0, short, NotchLayout.maxTitleWidth] {
                let bounds = layout.stripPanel(titleWidth: width)
                let cover = layout.compactCover(hovering: false, titleWidth: width)
                precondition(cover.width == cover.height && cover.minY >= 2 && cover.maxY <= height - 2)
                let shape = layout.capsulePath(expansion: 0, width: bounds.width, hover: 0)
                for x in [cover.minX, cover.maxX] {
                    for y in [cover.minY, cover.maxY] {
                        precondition(shape.contains(CGPoint(x: x, y: y)))
                    }
                }
                var previous = CGRect.zero
                for step in 0...20 {
                    let rect = layout.capsulePath(expansion: CGFloat(step) / 20, width: bounds.width,
                                                  hover: 0).boundingBoxOfPath
                    precondition(rect.midX == layout.panel.width / 2 && abs(rect.minY - (1 + (height - 1) * CGFloat(step) / 20)) < 0.001)
                    precondition(rect.width >= previous.width && rect.height >= previous.height)
                    previous = rect
                }
                precondition(previous.size == layout.expandedPanel.size)
                precondition(layout.expandedPanel.maxY == frame.maxY - height)
            }
        }
        let state = NotchState(present: true)
        state.announce("Loyal")
        precondition(state.titleWidth > 0)
        state.expanded = true
        state.announce("Ignored")
        state.expanded = false
        precondition(state.titleWidth == 0)
        print("PASS: title-only capsule, bounded width, intact cover, continuous outline and dismissal")
    }

    static func testTint() {
        let canvas = CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 256,
                               space: CGColorSpace(name: CGColorSpace.sRGB)!,
                               bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        precondition(ArtworkTint.sample(canvas.makeImage()!) == .neutral)
        func fill(_ x: Int, _ y: Int, _ r: CGFloat, _ g: CGFloat, _ b: CGFloat) {
            canvas.setFillColor(red: r, green: g, blue: b, alpha: 1)
            canvas.fill(CGRect(x: x, y: y, width: 32, height: 32))
        }
        fill(0, 32, 0.1, 0, 0)
        fill(32, 32, 0, 0, 1)
        fill(0, 0, 0, 0, 0)
        fill(32, 0, 1, 1, 1)
        let cover = canvas.makeImage()!
        let tint = ArtworkTint.sample(cover)
        precondition(tint.classicTexture(dark: true, highContrast: true) == nil)
        precondition(ArtworkTint.neutral.classicTexture(dark: false, highContrast: false) == nil)
        for (image, background) in [(tint.notch!, 0.0), (tint.darkMenu!, 0.12), (tint.lightMenu!, 0.65)] {
            let data = image.dataProvider!.data!
            withExtendedLifetime(data) {
                let bytes = CFDataGetBytePtr(data)!
                func pixel(_ x: Int, _ y: Int) -> SIMD3<Double> {
                    let offset = y * image.bytesPerRow + x * 4
                    return SIMD3(Double(bytes[offset]), Double(bytes[offset+1]), Double(bytes[offset+2])) / 255
                }
                let last = image.width - 1
                let red = pixel(0, 0), blue = pixel(last, 0)
                precondition(red.x > red.z && blue.z > blue.x)
                let gray = pixel(0, last)
                precondition(gray.x == gray.z && gray.x < pixel(last, last).x)
                let middle = pixel(last / 2, 0)
                precondition(middle.z > red.z && middle.z < blue.z)
                func linear(_ c: Double) -> Double {
                    c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
                }
                for y in 0...last {
                    for x in 0...last {
                        let c = pixel(x, y)
                        let l = 0.2126 * linear(c.x) + 0.7152 * linear(c.y) + 0.0722 * linear(c.z)
                        precondition((max(l, background) + 0.05) / (min(l, background) + 0.05) >= 3)
                    }
                }
            }
        }
        // A brick-red cover should retain its depth on the black notch.
        canvas.setFillColor(red: 165.0 / 255, green: 65.0 / 255, blue: 58.0 / 255, alpha: 1)
        canvas.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
        let brick = ArtworkTint.sample(canvas.makeImage()!).notch!
        let bytes = brick.dataProvider!.data! as Data
        let sample = bytes.prefix(3).map { Int($0) }
        precondition(zip(sample, [195, 93, 87]).allSatisfy { abs($0 - $1) <= 5 })
        print("PASS: notch brick red RGB", sample)

        let host = CapsuleSpectrumHostView(capsuleCount: 5)
        host.frame = CGRect(x: 0, y: 0, width: 32, height: 18)
        host.layoutSubtreeIfNeeded()
        host.setTexture(tint.notch, fallback: .gray)
        let bars = host.layer!.sublayers!.first!.sublayers!
        precondition(bars.count == 5)
        for (i, bar) in bars.enumerated() {
            precondition(bar.contents as AnyObject? === tint.notch && bar.masksToBounds)
            precondition(bar.contentsRect.midY == 0.5 && bar.contentsRect.height < 0.3)
            if i > 0 { precondition(bars[i-1].contentsRect.maxX < bar.contentsRect.minX) }
        }
        host.setTexture(nil, fallback: .labelColor)
        precondition(bars.allSatisfy { $0.contents == nil && $0.backgroundColor != nil })
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host
        host.setTexture(tint.notch, fallback: .gray)
        host.setTexture(tint.darkMenu, fallback: .gray)
        let reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ||
                      NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
        if !reduced {
            for bar in bars {
                let layers = bar.sublayers!
                precondition(layers.count == 2 && layers.last?.animation(forKey: "artworkFade")?.duration == 0.45)
                precondition(layers.last?.contentsRect == bar.contentsRect)
            }
        }
        CATransaction.flush()
        RunLoop.current.run(until: Date().addingTimeInterval(0.65))
        precondition(bars.allSatisfy { $0.sublayers?.isEmpty != false && $0.contents as AnyObject? === tint.darkMenu })
        host.setTexture(nil, fallback: .gray)
        CATransaction.flush()
        RunLoop.current.run(until: Date().addingTimeInterval(0.65))
        precondition(bars.allSatisfy { $0.contents == nil && $0.backgroundColor != nil && !$0.masksToBounds })
        window.contentView = nil
        print("PASS: rapid artwork fades settle on latest texture and release overlays on fallback")
        print("PASS: shared 2D artwork, dark hues, grayscale, contrast, centered crops and fallback")
    }

    static func testQualityDismissal() {
        let reason = AudioQualityUnavailableReason.unsupportedSource
        precondition(reason.rowLabel(language: .simplifiedChinese) == "Spotify暂不支持音质识别")
        precondition(reason.infoSymbol == "info.circle")
        precondition(reason.infoLabel(language: .simplifiedChinese) == "不再提示")
        for language in AppLanguage.allCases {
            precondition(reason.rowLabel(language: language).contains("Spotify"))
            let action = QualityExplanationView(reason: reason, language: language, hideUnsupportedDetails: {})
            let size = NSHostingView(rootView: action).fittingSize
            precondition(size.width >= 140 && size.width < 210 && size.height < 60, "Spotify action must stay compact")
        }
        let suite = "QualityDismissalTest-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: defaults)
        settings.audioQualityRecognitionEnabled = true
        let panel = NSPanel(contentRect: NSRect(x: 300, y: 300, width: 180, height: 80),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: QualityDetailsRow(state: .unavailable(.unsupportedSource),
            inNotch: true, hideUnsupportedDetails: { settings.hideUnsupportedQualityDetails = true }))
        host.frame = panel.contentView!.bounds
        panel.contentView!.addSubview(host)
        panel.orderFrontRegardless()
        defer { panel.orderOut(nil) }
        func settle() { RunLoop.current.run(until: Date().addingTimeInterval(0.3)) }
        func findButton(_ view: NSView) -> NotchInfoButton.Control? {
            if let button = view as? NotchInfoButton.Control { return button }
            return view.subviews.lazy.compactMap { findButton($0) }.first
        }
        settle()
        guard let button = findButton(host) else { fatalError("missing unsupported-source explanation button") }
        button.toggleExplanation()
        settle()
        precondition(button.popoverWindow?.isVisible == true)
        button.language = .english
        let explanation = button.popoverWindow?.contentViewController as? NSHostingController<QualityExplanationView>
        precondition(explanation?.rootView.reason == .unsupportedSource && explanation?.rootView.language == .english)
        guard let action = explanation?.rootView.hideUnsupportedDetails else { fatalError("missing hide action") }
        action()
        settle()
        precondition(button.popoverWindow == nil)
        precondition(settings.audioQualityRecognitionEnabled && settings.hideUnsupportedQualityDetails)
        precondition(AppSettings(defaults: defaults).hideUnsupportedQualityDetails)
        precondition(!settings.showsQualityDetails(for: .spotify) && settings.showsQualityDetails(for: .appleMusic))
        print("PASS: quality explanation action closes the popover and persists dismissal while keeping detection enabled")
    }

    static func testDisplays(_ settings: AppSettings, defaults: UserDefaults, qualityValue: VerifiedAudioQuality) {
        let frame = CGRect(x: -1600, y: -200, width: 1600, height: 900)
        let layout = NotchLayout(transparentScreen: frame, menuHeight: 24)!
        precondition(layout.compactPanel.midX == frame.midX && layout.compactPanel.maxY == frame.maxY)
        precondition(layout.compactPanel.width < 65 && layout.compactPanel.height == 24)
        precondition(layout.outline(expansion: 1).boundingBoxOfPath.minY == layout.compactHeight)
        let a = ImmersiveDisplay(id: "a", name: "Screen", layout: layout)
        let b = ImmersiveDisplay(id: "b", name: "Screen", layout: layout)
        let disabled = ImmersiveDisplay.updating([a,b], disabled: [], id: a.id, enabled: false)
        precondition(ImmersiveDisplay.enabled([a,b], excluding: disabled) == [b])
        precondition(ImmersiveDisplay.enabled([a], excluding: disabled) == [a])
        precondition(ImmersiveDisplay.updating([a,b], disabled: disabled, id: b.id, enabled: false) == disabled)
        precondition(ImmersiveDisplay.enabled([b,a], excluding: ["a","b"]) == [b])
        settings.disabledDisplays = disabled
        settings.announceTrack = false
        let restored = AppSettings(defaults: defaults)
        precondition(restored.disabledDisplays == disabled && !restored.announceTrack)
        settings.disabledDisplays = []
        settings.announceTrack = true
        print("PASS: display selection, fallback, persistence and offset transparent geometry")

        guard let screen = NSScreen.screens.first else { return }
        let provider = IdleProvider()
        let manager = NowPlayingManager(provider: provider)
        let quality = AudioQualityManager(mediaManager: manager, settings: settings,
                                          provider: TestQualityProvider(quality: qualityValue))
        func play(_ id: String) {
            provider.onMediaChanged?(MediaInfo(id: id, title: id, artist: "Artist", album: nil,
                                               application: .appleMusic, playbackState: .playing))
        }
        func wait(_ seconds: Double) { RunLoop.current.run(until: Date().addingTimeInterval(seconds)) }
        var starts = 0
        let spectrum = SpectrumSession(resolve: { _ in 123 }) { _, publish in
            starts += 1
            publish([0.1,0.2,0.7,0.2,0.1])
            try await Task.sleep(for: .seconds(30))
        }
        play("one")
        let strip = NotchLayout(transparentScreen: screen.frame.offsetBy(dx: 0, dy: -120), menuHeight: 24)!
        let panel = NotchPanel(layout: strip, manager: manager, settings: settings,
                               quality: quality, spectrum: spectrum, fullScreenCheck: { false })
        let other = NotchPanel(layout: layout, manager: manager, settings: settings,
                               quality: quality, spectrum: spectrum, fullScreenCheck: { false })
        panel.present()
        other.present()
        wait(0.6)
        precondition(starts == 1 && panel.frame.width == strip.compactPanel.width)
        @MainActor func findSpectrum(_ view: NSView) -> CapsuleSpectrumHostView? {
            if let bars = view as? CapsuleSpectrumHostView { return bars }
            for child in view.subviews {
                if let bars = findSpectrum(child) { return bars }
            }
            return nil
        }
        guard let bars = findSpectrum(panel.contentView!) else { fatalError("Missing transparent spectrum") }
        precondition(!panel.hasShadow && bars.layer?.shadowOpacity == 0, "Transparent spectrum must be shadow-free")
        checkRoundBars(bars, spacing: 2)
        other.setExpanded(true)
        wait(0.1)
        precondition(spectrum.meter.levels[2] == 0.7)
        other.detach()
        panel.appearance = NSAppearance(named: .aqua)
        play("two")
        wait(0.9)
        @MainActor func checkForeground(dark: Bool) {
            let view = panel.contentView!
            let image = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
            view.cacheDisplay(in: view.bounds, to: image)
            let scale = CGFloat(image.pixelsWide) / view.bounds.width
            let center = image.pixelsWide / 2
            precondition(image.colorAt(x: center, y: Int(scale * 2))!.alphaComponent == 0)
            func foreground(_ range: Range<Int>) -> CGFloat {
                var best: CGFloat = 0
                var value: CGFloat = 0
                for x in range {
                    for y in 0..<image.pixelsHigh {
                        let color = image.colorAt(x: x, y: y)!.usingColorSpace(.sRGB)!
                        if color.alphaComponent > best {
                            best = color.alphaComponent
                            value = color.greenComponent
                        }
                    }
                }
                precondition(best > 0.5)
                return value
            }
            let radius = Int(scale * 10)
            let text = foreground((center - radius)..<(center + radius))
            let bars = foreground((image.pixelsWide - Int(scale * 30))..<image.pixelsWide)
            precondition((text > 0.5) == dark && (bars > 0.5) == dark)
        }
        checkForeground(dark: false)
        panel.appearance = NSAppearance(named: .darkAqua)
        wait(0.65)
        checkForeground(dark: true)
        print("PASS: transparent menu area, light and dark title and spectrum")
        precondition(panel.frame.width == strip.stripPanel(titleWidth: NotchLayout.titleWidth("two")).width)
        play("Loyal")
        wait(2.8)
        precondition(panel.frame.width == strip.stripPanel(titleWidth: NotchLayout.titleWidth("Loyal")).width)
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            wait(1.0)
        } else {
            // Only the title crosses the centre four points, even when fully closed.
            @MainActor func titleAlpha() -> CGFloat {
                let view = panel.contentView!
                let rect = CGRect(x: view.bounds.midX - 2, y: 0, width: 4, height: view.bounds.height)
                let image = view.bitmapImageRepForCachingDisplay(in: rect)!
                view.cacheDisplay(in: rect, to: image)
                var sum: CGFloat = 0
                for x in 0..<image.pixelsWide {
                    for y in 0..<image.pixelsHigh {
                        sum += image.colorAt(x: x, y: y)!.alphaComponent
                    }
                }
                return sum
            }
            let full = titleAlpha()
            var partial = false
            for _ in 0..<25 {
                wait(0.04)
                let alpha = titleAlpha()
                if alpha > full * 0.02 && alpha < full * 0.95 { partial = true }
            }
            precondition(full > 0 && partial && titleAlpha() == 0, "Title must fade before disappearing")
            print("PASS: timed title dismissal renders intermediate opacity before closing")
        }
        precondition(panel.frame.width == strip.compactPanel.width)
        play(String(repeating: "Long title ", count: 10))
        wait(0.6)
        precondition(panel.frame.width == 220)
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            // Reverse direction before the long-to-short transition completes.
            // The spectrum must follow the latest title without continuing inward.
            @MainActor func spectrumEdge() -> CGFloat {
                let view = panel.contentView!
                let image = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
                view.cacheDisplay(in: view.bounds, to: image)
                let scale = CGFloat(image.pixelsWide) / view.bounds.width
                for x in (image.pixelsWide / 2..<image.pixelsWide).reversed() {
                    if image.colorAt(x: x, y: image.pixelsHigh / 2)!.alphaComponent > 0.25 {
                        return CGFloat(x + 1) / scale - view.bounds.midX
                    }
                }
                preconditionFailure("missing spectrum during rapid track change")
            }
            let target = NotchLayout.maxStripWidth / 2 - 7
            let first = spectrumEdge()
            wait(0.08)
            let second = spectrumEdge()
            precondition(abs(first - target) <= 2 && abs(second - target) <= 2,
                         "first reveal after dismissal: \(first), \(second), expected \(target)")
            for delay in [0.15, 0.08] {
                play("A")
                wait(delay)
                let start = spectrumEdge()
                play(String(repeating: "Another long title ", count: 8))
                var samples = [start]
                for _ in 0..<15 {
                    wait(0.04)
                    samples.append(spectrumEdge())
                }
                precondition(start < target && samples.min()! >= start - 4 && abs(samples.last! - target) <= 2,
                             "expected \(target) after reversal, got \(samples)")
            }
            for title in ["Short", "A much longer title", "B", "Medium length", "C", "Latest"] {
                play(title)
                wait(0.1)
            }
            wait(0.65)
            let latest = strip.stripPanel(titleWidth: NotchLayout.titleWidth("Latest"))
            precondition(panel.frame == latest && abs(spectrumEdge() - (latest.width / 2 - 7)) <= 2)
            print("PASS: interrupted title animation follows newest width")
        }
        panel.setExpanded(true)
        wait(0.6)
        precondition(panel.frame == strip.expandedPanel && spectrum.meter.levels[2] == 0)
        let canvas = panel.contentView!.subviews[0]
        precondition(abs(canvas.frame.maxY - panel.contentView!.bounds.maxY - strip.compactHeight) < 0.01,
                     "unexpected canvas offset \(canvas.frame)")
        play("during details")
        wait(0.1)
        panel.setExpanded(false)
        wait(0.7)
        precondition(panel.frame.width == strip.compactPanel.width)
        settings.announceTrack = false
        play("disabled")
        wait(0.6)
        precondition(panel.frame.width == strip.compactPanel.width)
        settings.announceTrack = true
        panel.detach()
        print("PASS: shared capture, consecutive track changes, transparent panel expansion and trimming")
    }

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
