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

    var body: some View {
        Group {
            if let artworkURL = mediaInfo.artworkURL, !artworkURL.isFileURL {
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
                        ArtworkFace(image: nil, size: size)
                    }
                }
            } else {
                ArtworkFace(image: decodedImage, size: size)
            }
        }
        .id(mediaInfo.id)
        .task(id: ArtworkKey(trackID: mediaInfo.id, url: mediaInfo.artworkURL)) {
            decodedImage = nil
            guard let url = mediaInfo.artworkURL, url.isFileURL,
                  let image = await artworkThumbnail(url: url, maxSize: 512),
                  !Task.isCancelled else { return }
            decodedImage = NSImage(cgImage: image, size: .zero)
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .accessibilityLabel(
            String(format: L10n.text(.artworkAccessibility), mediaInfo.title)
        )
    }
}

struct ArtworkFace: View {
    let image: NSImage?
    let size: CGFloat

    var body: some View {
        if let image {
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .antialiased(true)
                .scaledToFill()
                .blur(radius: 0.25, opaque: false)
                .scaleEffect(1.02)
        } else {
            artworkPlaceholder
        }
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

func artworkThumbnail(url: URL, maxSize: Int) async -> CGImage? {
    let data: Data?
    if url.isFileURL {
        data = nil
    } else {
        data = try? await URLSession.shared.data(from: url).0
        guard !Task.isCancelled, data != nil else { return nil }
    }
    return await Task.detached(priority: .utility) { () -> CGImage? in
        let source = data.map { CGImageSourceCreateWithData($0 as CFData, nil) }
            ?? CGImageSourceCreateWithURL(url as CFURL, nil)
        guard let source else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maxSize,
            kCGImageSourceShouldCacheImmediately: true
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }.value
}
