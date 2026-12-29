import SwiftUI
import ImageIO

struct CoverTurn {
    static let duration = 0.42
    static let fadeDuration = 0.18

    private var trackID: String?
    private var album: String?
    private(set) var image: NSImage?
    private(set) var outgoing: NSImage?
    private(set) var underlay: NSImage?
    private(set) var started: TimeInterval?
    private(set) var fadeStarted: TimeInterval?
    private(set) var generation = 0

    var deadline: TimeInterval? {
        [started.map { $0 + Self.duration }, fadeStarted.map { $0 + Self.fadeDuration }]
            .compactMap { $0 }.max()
    }

    // A later URL for the same track fills the existing face without another turn.
    mutating func begin(_ media: MediaInfo, at now: TimeInterval, reduceMotion: Bool) {
        generation += 1
        let name = media.album?.trimmingCharacters(in: .whitespacesAndNewlines)
        let sameAlbum = name?.isEmpty == false && name == album
        album = name
        guard trackID != media.id else { return }
        let initial = trackID == nil
        trackID = media.id
        // Keep a turn already heading toward this album, even during rapid skips.
        if sameAlbum { return }
        let visible = progress(at: now) < 0.5 ? outgoing : image
        finish()
        let hasArtwork = media.artworkURL != nil
        image = nil
        guard !initial, !reduceMotion, visible != nil || hasArtwork else { return }
        outgoing = visible
        started = now
    }

    mutating func resolve(_ result: NSImage?, generation request: Int, at now: TimeInterval) {
        guard request == generation else { return }
        // Until the edge crosses the viewer, the back can change invisibly.
        let fade = progress(at: now) >= 0.5 && (image != nil || result != nil)
        underlay = fade ? image : nil
        fadeStarted = fade ? now : nil
        image = result
    }

    mutating func finish() {
        started = nil
        fadeStarted = nil
        outgoing = nil
        underlay = nil
    }

    func progress(at now: TimeInterval) -> Double {
        guard let started else { return 1 }
        let t = min(1, max(0, (now - started) / Self.duration))
        return t * t * (3 - 2 * t)
    }

    func opacity(at now: TimeInterval) -> Double {
        guard let fadeStarted else { return 1 }
        return min(1, max(0, (now - fadeStarted) / Self.fadeDuration))
    }

    static func angle(_ progress: Double) -> Double {
        (progress < 0.5 ? progress : progress - 1) * 180
    }
}

struct AlbumArtworkView: View {
    let media: MediaInfo
    let size: CGFloat
    let cornerRadius: CGFloat
    var notchTint: Binding<ArtworkTint>? = nil
    var fitArtwork = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var turn = CoverTurn()

    private struct Request: Equatable {
        let id: String
        let url: URL?
    }

    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    @ViewBuilder private func face(_ image: NSImage?) -> some View {
        if image == nil && notchTint != nil {
            Color(white: 0.33)
        } else {
            ArtworkFace(image: image, size: size, fitArtwork: fitArtwork)
        }
    }

    var body: some View {
        TimelineView(.animation(paused: turn.deadline == nil)) { _ in
            let time = now
            let progress = turn.progress(at: time)
            ZStack {
                if progress < 0.5 {
                    face(turn.outgoing)
                } else {
                    if turn.fadeStarted != nil { face(turn.underlay) }
                    face(turn.image).opacity(turn.opacity(at: time))
                }
            }
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .compositingGroup()
            .rotation3DEffect(.degrees(CoverTurn.angle(progress)), axis: (0, 1, 0), perspective: 0.45)
            .blur(radius: 7 * sin(.pi * progress))
        }
        .opacity(notchTint != nil && media.playbackState == .paused ? 0.58 : 1)
        .animation(.easeInOut(duration: 0.22), value: media.playbackState)
        .accessibilityLabel(String(format: L10n.text(.artworkAccessibility), media.title))
        .task(id: turn.deadline) {
            guard let end = turn.deadline else { return }
            try? await Task.sleep(for: .seconds(max(0, end - now)))
            if !Task.isCancelled && turn.deadline == end { turn.finish() }
        }
        .task(id: Request(id: media.id, url: media.artworkURL)) {
            guard !Task.isCancelled else { return }
            turn.begin(media, at: now, reduceMotion: reduceMotion)
            let request = turn.generation
            // A missing URL on the same album need not replace a known cover.
            if media.artworkURL == nil && turn.image != nil { return }
            guard let url = media.artworkURL, let image = await artworkThumbnail(url: url, maxSize: 512) else {
                guard !Task.isCancelled, request == turn.generation else { return }
                turn.resolve(nil, generation: request, at: now)
                guard let notchTint else { return }
                // Music can publish a track before its artwork URL arrives.
                try? await Task.sleep(for: ArtworkTint.missingArtworkDelay)
                guard !Task.isCancelled, request == turn.generation else { return }
                notchTint.wrappedValue = .neutral
                return
            }
            guard !Task.isCancelled, request == turn.generation else { return }
            turn.resolve(NSImage(cgImage: image, size: .zero), generation: request, at: now)
            guard let notchTint else { return }
            let color = await ArtworkTintCache.shared.tint(for: image, trackID: media.id, url: url)
            if !Task.isCancelled && request == turn.generation { notchTint.wrappedValue = color }
        }
    }
}

private struct ArtworkFace: View {
    let image: NSImage?
    let size: CGFloat
    let fitArtwork: Bool

    var body: some View {
        if let image {
            let artwork = Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .antialiased(true)
            if fitArtwork {
                artwork.scaledToFit()
            } else {
                artwork.scaledToFill()
                    .blur(radius: 0.25, opaque: false)
                    .scaleEffect(1.02)
            }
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
