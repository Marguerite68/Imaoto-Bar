import CoreAudio
import AppKit
import SwiftUI

extension NotchHarness {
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
}
