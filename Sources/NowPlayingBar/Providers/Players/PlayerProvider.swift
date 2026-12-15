import Foundation

protocol PlayerProvider {
    var source: MediaSource { get }
    var playbackNotification: Notification.Name? { get }
    @MainActor func read() async throws -> MediaInfo?
}

extension PlayerProvider {
    var playbackNotification: Notification.Name? { nil }
}

extension MediaInfo {
    init?(scriptOutput: String, source: MediaSource) throws {
        guard !scriptOutput.isEmpty else { return nil }

        let fields = scriptOutput.split(
            separator: "\u{001E}",
            maxSplits: 6,
            omittingEmptySubsequences: false
        ).map(String.init)
        guard (6...7).contains(fields.count), fields[0] == source.rawValue, !fields[3].isEmpty else {
            throw MediaReadError.invalidResponse
        }

        let playbackState: PlaybackState
        switch fields[1].lowercased() {
        case "playing": playbackState = .playing
        case "paused": playbackState = .paused
        case "stopped": playbackState = .stopped
        default: throw MediaReadError.invalidResponse
        }

        let fallbackID = [fields[3], fields[4], fields[5]].joined(separator: "|")
        let artworkURL = fields.count == 7 ? Self.artworkURL(from: fields[6]) : nil
        self.init(
            id: "\(fields[0]):\(fields[2].isEmpty ? fallbackID : fields[2])",
            title: fields[3],
            artist: fields[4].isEmpty ? nil : fields[4],
            album: fields[5].isEmpty ? nil : fields[5],
            artworkURL: artworkURL,
            application: source,
            playbackState: playbackState
        )
    }

    private static func artworkURL(from location: String) -> URL? {
        guard !location.isEmpty else { return nil }
        if location.hasPrefix("/") {
            let url = URL(fileURLWithPath: location)
            return FileManager.default.fileExists(atPath: url.path) ? url : nil
        }

        guard let url = URL(string: location),
              ["http", "https"].contains(url.scheme?.lowercased() ?? "") else {
            return nil
        }
        return url
    }
}
