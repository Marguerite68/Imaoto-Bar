import AppKit
import SwiftUI
import ImageIO

struct AlbumArtworkView: View {
    let mediaInfo: MediaInfo
    private struct ArtworkKey: Equatable {
        let trackID: String
        let url: URL?
    }

    @State private var localImage: NSImage?
    var size: CGFloat = 84
    var cornerRadius: CGFloat = 4

    var body: some View {
        Group {
            if let artworkURL = mediaInfo.artworkURL, artworkURL.isFileURL,
               let artworkImage = localImage {
                Image(nsImage: artworkImage)
                    .resizable()
                    .interpolation(.high)
                    .antialiased(true)
                    .scaledToFill()
                    .blur(radius: 0.25, opaque: false)
                    .scaleEffect(1.02)
            } else if let artworkURL = mediaInfo.artworkURL, !artworkURL.isFileURL {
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
            localImage = nil
            guard let url = mediaInfo.artworkURL, url.isFileURL else { return }
            let image = await Task.detached(priority: .utility) { () -> CGImage? in
                guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
                let options: [CFString: Any] = [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceThumbnailMaxPixelSize: 512,
                    kCGImageSourceShouldCacheImmediately: true
                ]
                return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
            }.value
            guard !Task.isCancelled, let image else { return }
            localImage = NSImage(cgImage: image, size: .zero)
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
