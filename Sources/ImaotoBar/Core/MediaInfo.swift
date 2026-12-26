import Foundation

enum PlaybackState: String, Sendable {
    case playing
    case paused
    case stopped
    case unknown

    var displayName: String { displayName(language: .current) }

    func displayName(language: AppLanguage) -> String {
        switch self {
        case .playing: L10n.text(.playing, language: language)
        case .paused: L10n.text(.paused, language: language)
        case .stopped: L10n.text(.stopped, language: language)
        case .unknown: L10n.text(.unknown, language: language)
        }
    }
}

struct MediaInfo: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    let artist: String?
    let album: String?
    let artworkURL: URL?
    let application: MediaSource
    let playbackState: PlaybackState
    var isFavorite: Bool?

    init(
        id: String,
        title: String,
        artist: String?,
        album: String?,
        artworkURL: URL? = nil,
        application: MediaSource,
        playbackState: PlaybackState,
        isFavorite: Bool? = nil
    ) {
        self.id = id
        self.title = title
        self.artist = artist
        self.album = album
        self.artworkURL = artworkURL
        self.application = application
        self.playbackState = playbackState
        self.isFavorite = application == .appleMusic ? isFavorite : nil
    }

    var menuBarText: String {
        guard let artist, !artist.isEmpty else { return title }
        return "\(title) · \(artist)"
    }

    func replacingPlaybackState(with state: PlaybackState) -> MediaInfo {
        MediaInfo(
            id: id,
            title: title,
            artist: artist,
            album: album,
            artworkURL: artworkURL,
            application: application,
            playbackState: state,
            isFavorite: isFavorite
        )
    }
}
