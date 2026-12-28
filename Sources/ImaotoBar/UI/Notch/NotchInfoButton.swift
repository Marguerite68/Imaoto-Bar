import AppKit
import SwiftUI

// The panel also handles clicks on the background. Use the actual control's
// window coordinates so the hit area follows wrapping, language and animation.
struct NotchInfoButton: NSViewRepresentable {
    let reason: AudioQualityUnavailableReason
    let language: AppLanguage
    var hideUnsupportedDetails: (() -> Void)? = nil

    func makeNSView(context: Context) -> Control { Control(frame: .zero) }

    func updateNSView(_ button: Control, context: Context) {
        button.hideUnsupportedDetails = hideUnsupportedDetails
        button.reason = reason
        button.language = language
        button.setAccessibilityLabel(L10n.text(.whyNoQualityInfo, language: language))
    }

    static func dismantleNSView(_ button: Control, coordinator: ()) {
        button.dismiss()
    }

    final class Control: NSButton {
        private let popover = NSPopover()
        var popoverWindow: NSWindow? { popover.contentViewController?.view.window }
        var language: AppLanguage = .current {
            didSet {
                if oldValue != language, popover.isShown, let reason {
                    (popover.contentViewController as? NSHostingController<QualityExplanationView>)?.rootView =
                        explanationView(reason)
                }
            }
        }
        var hideUnsupportedDetails: (() -> Void)?

        private func explanationView(_ reason: AudioQualityUnavailableReason) -> QualityExplanationView {
            QualityExplanationView(reason: reason, language: language, hideUnsupportedDetails: { [weak self] in
                guard let self else { return }
                let action = hideUnsupportedDetails
                dismiss()
                action?()
            })
        }

        var reason: AudioQualityUnavailableReason? {
            didSet { if oldValue != reason { dismiss() } }
        }

        override init(frame: NSRect) {
            super.init(frame: frame)
            title = ""
            isBordered = false
            imagePosition = .imageOnly
            image = NSImage(systemSymbolName: "questionmark.circle", accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: 11, weight: .regular))
            contentTintColor = .secondaryLabelColor
            target = self
            action = #selector(toggleExplanation)
            popover.behavior = .applicationDefined
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let panel = window as? NotchPanel {
                panel.infoButton = self
            } else {
                dismiss()
            }
        }

        @objc func toggleExplanation() {
            if popover.isShown { dismiss(); return }
            guard let reason, window != nil else { return }
            popover.contentViewController = NSHostingController(rootView: explanationView(reason))
            popover.show(relativeTo: bounds, of: self, preferredEdge: .minY)
        }

        func dismiss() {
            if popover.isShown { popover.close() }
            popover.contentViewController = nil
        }
    }
}
