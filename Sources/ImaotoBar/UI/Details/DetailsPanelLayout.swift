import AppKit

enum DetailsPanelLayout {
    static let padding: CGFloat = 20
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

    static func artworkRadius(recognitionEnabled: Bool) -> CGFloat {
        artworkSize(recognitionEnabled: recognitionEnabled) * 0.1
    }

    // Concentric corners keep the inset visually even around the cover.
    static func panelRadius(for size: NSSize) -> CGFloat {
        guard size.width == mediaWidth else { return 14 }
        let recognition = size.height == height(recognitionEnabled: true)
        return padding + artworkRadius(recognitionEnabled: recognition)
    }

    static func height(recognitionEnabled: Bool) -> CGFloat {
        artworkSize(recognitionEnabled: recognitionEnabled) + 2 * padding
    }

    static func artworkSize(recognitionEnabled: Bool) -> CGFloat {
        recognitionEnabled ? 112 : 84
    }
}
