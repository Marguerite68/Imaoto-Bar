import AppKit

enum DetailsPanelLayout {
    static let mediaWidth: CGFloat = 420
    static let metadataArtworkSpacing: CGFloat = 16
    static var idleMessage: String { L10n.text(.noReadableMedia) }
    static var idleContentSize: NSSize {
        let messageSize = (idleMessage as NSString).size(
            withAttributes: [.font: NSFont.systemFont(ofSize: 13)]
        )
        return NSSize(
            width: ceil(messageSize.width + 40),
            height: ceil(messageSize.height + 36)
        )
    }

    static func contentSize(
        for mediaInfo: MediaInfo?,
        recognitionEnabled: Bool
    ) -> NSSize {
        guard mediaInfo != nil else { return idleContentSize }

        return NSSize(
            width: mediaWidth,
            height: height(recognitionEnabled: recognitionEnabled)
        )
    }

    static func height(recognitionEnabled: Bool) -> CGFloat {
        recognitionEnabled ? 140 : 116
    }

    static func artworkSize(recognitionEnabled: Bool) -> CGFloat {
        recognitionEnabled ? 112 : 84
    }

    static func padding(recognitionEnabled: Bool) -> CGFloat {
        recognitionEnabled ? 14 : 16
    }
}
