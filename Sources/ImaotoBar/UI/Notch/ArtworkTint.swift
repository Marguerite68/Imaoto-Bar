import AppKit
import Accelerate

struct ArtworkTint: Equatable, Sendable {
    let notch: CGImage?
    let darkMenu: CGImage?
    let lightMenu: CGImage?

    static let missingArtworkDelay = Duration.milliseconds(250)
    static let neutral = ArtworkTint(notch: nil, darkMenu: nil, lightMenu: nil)

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.notch === rhs.notch && lhs.darkMenu === rhs.darkMenu && lhs.lightMenu === rhs.lightMenu
    }

    func classicTexture(dark: Bool, highContrast: Bool) -> CGImage? {
        highContrast ? nil : (dark ? darkMenu : lightMenu)
    }

    // Three small box filters approximate a Gaussian. Extend the edges so
    // the outermost capsules don't pick up a transparent border.
    static func sample(_ image: CGImage) -> ArtworkTint {
        let side = 16
        let stride = side * 4
        let format = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8,
                                      bytesPerRow: stride, space: space, bitmapInfo: format),
              let data = context.data else { return .neutral }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        let scratch = UnsafeMutableRawPointer.allocate(byteCount: side * stride, alignment: 16)
        defer { scratch.deallocate() }
        var source = vImage_Buffer(data: data, height: UInt(side), width: UInt(side), rowBytes: stride)
        var target = source
        target.data = scratch
        for _ in 0..<3 {
            guard vImageBoxConvolve_ARGB8888(&source, &target, nil, 0, 0, 5, 5, nil,
                                              vImage_Flags(kvImageEdgeExtend)) == kvImageNoError else { return .neutral }
            swap(&source, &target)
        }
        let pixels = source.data.assumingMemoryBound(to: SIMD4<UInt8>.self)
        guard (0..<side * side).contains(where: { pixels[$0].w > 32 }) else { return .neutral }

        func texture(_ style: Style) -> CGImage? {
            guard let canvas = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8,
                                         bytesPerRow: stride, space: space, bitmapInfo: format),
                  let output = canvas.data?.assumingMemoryBound(to: SIMD4<UInt8>.self) else { return nil }
            for i in 0..<side * side {
                let pixel = pixels[i]
                // Composite transparent regions over neutral gray.
                let gray = (255 - Double(pixel.w)) / 2
                let rgb = (SIMD3<Double>(Double(pixel.x), Double(pixel.y), Double(pixel.z)) + gray) / 255
                output[i] = style.correct(rgb)
            }
            return canvas.makeImage()
        }
        return ArtworkTint(notch: texture(.notch), darkMenu: texture(.dark), lightMenu: texture(.light))
    }

    private enum Style {
        case notch, dark, light

        func correct(_ rgb: SIMD3<Double>) -> SIMD4<UInt8> {
            let luma = 0.2126 * rgb.x + 0.7152 * rgb.y + 0.0722 * rgb.z
            let base: Double
            // Leave headroom for a translucent menu (background luminance 0.12 / 0.65).
            switch self {
            case .notch:
                // On black, 0.36 sRGB keeps even the darkest gray above 3:1.
                // Ease off the lift in midtones while retaining the highlight ceiling.
                base = 0.36 + 0.16 * luma + 0.34 * luma * luma
            case .dark: base = 0.73 + 0.17 * luma
            case .light: base = 0.22 + 0.19 * luma
            }
            let chroma = rgb - luma
            // Lift dim hues and scale all channels together to avoid hue shifts.
            let limit = min(0.48 / max(0.01, chroma.max() - chroma.min()),
                            (1 - base) / max(0.01, chroma.max()), base / max(0.01, -chroma.min()))
            // Roll off smoothly as a channel approaches the edge of the gamut.
            let gain = 1.8 * limit / sqrt(limit * limit + 1.8 * 1.8)
            var color = base + chroma * gain
            if self == .light {
                func linear(_ c: Double) -> Double {
                    c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
                }
                let brightness = 0.2126 * linear(color.x) + 0.7152 * linear(color.y) + 0.0722 * linear(color.z)
                if brightness > 0.175 { color *= 0.175 / brightness }
            }
            func byte(_ c: Double) -> UInt8 { UInt8(clamping: Int((c * 255).rounded())) }
            return SIMD4(byte(color.x), byte(color.y), byte(color.z), 255)
        }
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
