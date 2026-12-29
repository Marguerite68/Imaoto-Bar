import AppKit
import SwiftUI

@MainActor
enum MenuBarTemplateImageRenderer {
    static func textImage(
        text: String,
        font: NSFont,
        height: CGFloat,
        minimumWidth: CGFloat = 0,
        maximumWidth: CGFloat? = nil
    ) -> NSImage {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor.black
        ]
        let measuredSize = (text as NSString).size(withAttributes: attributes)
        let imageSize = NSSize(
            width: min(maximumWidth ?? .greatestFiniteMagnitude, max(1, minimumWidth, ceil(measuredSize.width))),
            height: height
        )
        let image = NSImage(size: imageSize, flipped: true) { _ in
            let origin = NSPoint(
                x: 0,
                y: floor((height - measuredSize.height) / 2)
            )
            (text as NSString).draw(at: origin, withAttributes: attributes)
            // Fade only overflowing glyphs, preserving the template alpha used
            // by AppKit to tint the text. Leave the rest of the capsule intact.
            if measuredSize.width > imageSize.width,
               let context = NSGraphicsContext.current?.cgContext,
               let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceGray(),
                                         colors: [NSColor(white: 0, alpha: 0).cgColor,
                                                  NSColor(white: 0, alpha: 1).cgColor] as CFArray,
                                         locations: [0, 1]) {
                context.saveGState()
                context.setBlendMode(.destinationOut)
                context.drawLinearGradient(gradient,
                    start: CGPoint(x: max(0, imageSize.width - 24), y: 0),
                    end: CGPoint(x: imageSize.width, y: 0), options: [])
                context.restoreGState()
            }
            return true
        }
        image.isTemplate = true
        return image
    }

    static func qualityBadgeImage(
        tier: AudioQualityTier,
        size: NSSize
    ) -> NSImage {
        let image = NSImage(size: size, flipped: true) { bounds in
            let badge = RoundedRectangle(cornerRadius: 3, style: .continuous)
            let path = NSBezierPath(cgPath: badge.path(in: bounds.insetBy(dx: 0.5, dy: 0.5)).cgPath)
            NSColor.black.withAlphaComponent(0.82).setStroke()
            path.lineWidth = 1
            path.stroke()

            let paragraph = NSMutableParagraphStyle()
            paragraph.alignment = .center
            let attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 7.5, weight: .semibold),
                .foregroundColor: NSColor.black,
                .paragraphStyle: paragraph,
                .kern: 0.2
            ]
            (tier.badgeText as NSString).draw(
                in: CGRect(x: 1, y: 2.2, width: bounds.width - 2, height: 10),
                withAttributes: attributes
            )
            return true
        }
        image.isTemplate = true
        return image
    }
}
