import AppKit

struct ArtworkTint: Equatable, Sendable {
    let red: CGFloat
    let green: CGFloat
    let blue: CGFloat

    static let neutral = ArtworkTint(red: 0.56, green: 0.56, blue: 0.56)

    var color: CGColor {
        NSColor(srgbRed: red, green: green, blue: blue, alpha: 1).cgColor
    }

    // Sample the decoded cover once. Voting by hue avoids averaging complementary
    // colors into grey or letting a white border dominate a small colored subject.
    static func sample(_ image: CGImage) -> ArtworkTint {
        let side = 24
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let rendered = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let context = CGContext(data: buffer.baseAddress, width: side, height: side,
                                          bitsPerComponent: 8, bytesPerRow: side * 4, space: space,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue |
                                              CGBitmapInfo.byteOrder32Big.rawValue) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard rendered else { return .neutral }

        var bins = [SIMD4<Double>](repeating: .zero, count: 12)
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let alpha = Double(pixels[i + 3])
            guard alpha > 180 else { continue }
            let r = Double(pixels[i]) / alpha
            let g = Double(pixels[i + 1]) / alpha
            let b = Double(pixels[i + 2]) / alpha
            let chroma = max(r, g, b) - min(r, g, b)
            let luma = 0.213 * r + 0.715 * g + 0.072 * b
            guard chroma > 0.08, luma > 0.05, luma < 0.95 else { continue }
            let hue = atan2(1.732 * (g - b), 2 * r - g - b)
            let index = (Int((hue * 6 / .pi).rounded()) + 12) % 12
            bins[index] += SIMD4(r, g, b, 1) * chroma
        }
        guard let best = bins.max(by: { $0.w < $1.w }), best.w > 2 else { return .neutral }
        let rgb = best / best.w
        let luma = 0.213 * rgb.x + 0.715 * rgb.y + 0.072 * rgb.z
        let spread = max(rgb.x, rgb.y, rgb.z) - min(rgb.x, rgb.y, rgb.z)
        let strength = min(0.7, 0.23 / max(spread, 0.001))
        func channel(_ raw: Double) -> CGFloat {
            CGFloat(min(0.73, max(0.34, 0.56 + (raw - luma) * strength)))
        }
        return ArtworkTint(red: channel(rgb.x), green: channel(rgb.y), blue: channel(rgb.z))
    }
}

actor ArtworkTintCache {
    static let shared = ArtworkTintCache()
    private var entries: [String: ArtworkTint] = [:]
    private var order: [String] = []

    func tint(trackID: String, url: URL) async -> ArtworkTint {
        if let cached = entries[trackID + "\u{0}" + url.absoluteString] { return cached }
        guard !Task.isCancelled, let image = await artworkThumbnail(url: url, maxSize: 64),
              !Task.isCancelled else { return .neutral }
        return tint(for: image, trackID: trackID, url: url)
    }

    func tint(for image: CGImage, trackID: String, url: URL) -> ArtworkTint {
        // Music reuses two file names for different tracks.
        let key = trackID + "\u{0}" + url.absoluteString
        if let cached = entries[key] { return cached }
        let result = ArtworkTint.sample(image)
        if order.count == 64 { entries.removeValue(forKey: order.removeFirst()) }
        order.append(key)
        entries[key] = result
        return result
    }
}
