import AppKit
import SwiftUI
import ImageIO

struct AlbumArtworkView: View {
    let mediaInfo: MediaInfo
    private struct ArtworkKey: Equatable {
        let trackID: String
        let url: URL?
    }

    @State private var decodedImage: NSImage?
    var size: CGFloat = 84
    var cornerRadius: CGFloat = 4
    var onTint: ((ArtworkTint) -> Void)?

    var body: some View {
        Group {
            if let artworkImage = decodedImage {
                Image(nsImage: artworkImage)
                    .resizable()
                    .interpolation(.high)
                    .antialiased(true)
                    .scaledToFill()
                    .blur(radius: 0.25, opaque: false)
                    .scaleEffect(1.02)
            } else if onTint == nil, let artworkURL = mediaInfo.artworkURL, !artworkURL.isFileURL {
                AsyncImage(url: artworkURL) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .interpolation(.high)
                            .antialiased(true)
                            .scaledToFill()
                            .blur(radius: 0.25, opaque: false)
                            .scaleEffect(1.02)
                    default:
                        artworkPlaceholder
                    }
                }
            } else {
                artworkPlaceholder
            }
        }
        .id(mediaInfo.id)
        .task(id: ArtworkKey(trackID: mediaInfo.id, url: mediaInfo.artworkURL)) {
            decodedImage = nil
            guard let url = mediaInfo.artworkURL else {
                onTint?(.neutral)
                return
            }
            // Immersive mode needs the pixels for both display and color extraction.
            // Fetch remote artwork once, with the lifetime of this track's view.
            guard url.isFileURL || onTint != nil else { return }
            let data: Data?
            if url.isFileURL {
                data = nil
            } else {
                data = try? await URLSession.shared.data(from: url).0
                guard !Task.isCancelled else { return }
                guard data != nil else { onTint?(.neutral); return }
            }
            let image = await Task.detached(priority: .utility) { () -> CGImage? in
                let source = data.map { CGImageSourceCreateWithData($0 as CFData, nil) }
                    ?? CGImageSourceCreateWithURL(url as CFURL, nil)
                guard let source else { return nil }
                let options: [CFString: Any] = [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceThumbnailMaxPixelSize: 512,
                    kCGImageSourceShouldCacheImmediately: true
                ]
                return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
            }.value
            guard !Task.isCancelled else { return }
            guard let image else { onTint?(.neutral); return }
            decodedImage = NSImage(cgImage: image, size: .zero)
            if let onTint {
                let tint = await ArtworkTintCache.shared.tint(for: image, trackID: mediaInfo.id, url: url)
                if !Task.isCancelled { onTint(tint) }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .accessibilityLabel(
            String(format: L10n.text(.artworkAccessibility), mediaInfo.title)
        )
    }

    private var artworkPlaceholder: some View {
        ZStack {
            Color(nsColor: .darkGray)
            Image(systemName: "music.note")
                .font(.system(size: min(31, size * 0.5), weight: .medium))
                .foregroundStyle(Color(nsColor: .lightGray))
        }
    }
}
