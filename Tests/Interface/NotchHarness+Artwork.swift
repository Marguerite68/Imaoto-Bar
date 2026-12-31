import CoreAudio
import AppKit
import SwiftUI

extension NotchHarness {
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
}
