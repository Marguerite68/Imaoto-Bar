import AppKit
import ApplicationServices
import Foundation

actor AppleMusicAccessibilityQualityProvider: AudioQualityProvider {
    nonisolated let identifier = "apple-music-accessibility"
    private let runScript: @Sendable (String, [String]) async throws -> String

    init(runScript: @escaping @Sendable (String, [String]) async throws -> String = {
        try await AppleScriptRunner.run($0, arguments: $1)
    }) {
        self.runScript = runScript
    }

    private var managedWindow: (pid: pid_t, id: Int, origin: String)?
    private var windowObserver: MusicWindowObserver?
    private var changeHandler: (@Sendable () -> Void)?
    private var nextRecovery = ContinuousClock.now

    func currentQuality(for mediaInfo: MediaInfo) async -> AudioQualityProviderResult {
        guard mediaInfo.application == .appleMusic else {
            return .unavailable(.unsupportedSource)
        }
        guard mediaInfo.playbackState == .playing else {
            return .unavailable(.noCurrentMedia)
        }
        guard AXIsProcessTrusted() else {
            return .unavailable(.accessibilityPermissionRequired)
        }
        guard let processIdentifier = await MainActor.run(body: {
            Self.musicProcessIdentifier()
        }) else {
            return .unavailable(.providerUnavailable)
        }

        if let changeHandler {
            if windowObserver == nil { windowObserver = await MusicWindowObserver() }
            await windowObserver?.watch(processID: processIdentifier, onChange: changeHandler)
        }
        if managedWindow?.pid != processIdentifier { managedWindow = nil }
        let result = Self.scanMusicPlaybackControls(processIdentifier: processIdentifier, providerIdentifier: identifier)
        guard result == .unavailable(.providerUnavailable), !Task.isCancelled,
              ContinuousClock.now >= nextRecovery else { return result }
        nextRecovery = .now + .seconds(30)
        // Finish acquiring the window identity even if the requesting track changes.
        let token = await Task {
            try? await runScript("EnsureMusicQualityWindow", [])
        }.value
        guard let fields = token?.split(separator: "|"), fields.count == 2,
              ["new", "hidden"].contains(String(fields[0])), let id = Int(fields[1]),
              await MainActor.run(body: { Self.musicProcessIdentifier() }) == processIdentifier else {
            return result
        }
        managedWindow = (processIdentifier, id, String(fields[0]))
        nextRecovery = .now
        guard !Task.isCancelled else { return result }
        return Self.scanMusicPlaybackControls(processIdentifier: processIdentifier, providerIdentifier: identifier)
    }

    func setChangeHandler(_ handler: (@Sendable () -> Void)?) async {
        changeHandler = handler
        if handler == nil {
            await windowObserver?.stop()
            windowObserver = nil
        }
    }

    func stopMonitoring() async {
        await setChangeHandler(nil)
        guard let window = managedWindow else { return }
        managedWindow = nil
        nextRecovery = .now
        guard await MainActor.run(body: { Self.musicProcessIdentifier() }) == window.pid else { return }
        _ = await Task {
            try? await runScript("CloseMusicQualityWindow", [String(window.id), window.origin])
        }.value
    }

    @MainActor
    private static func musicProcessIdentifier() -> pid_t? {
        NSRunningApplication.runningApplications(
            withBundleIdentifier: "com.apple.Music"
        ).first?.processIdentifier
    }

    nonisolated private static func scanMusicPlaybackControls(
        processIdentifier: pid_t,
        providerIdentifier: String
    ) -> AudioQualityProviderResult {
        let application = AXUIElementCreateApplication(processIdentifier)
        AXUIElementSetMessagingTimeout(application, 0.4)
        guard let windows = arrayAttribute(kAXWindowsAttribute as CFString, of: application),
              !windows.isEmpty else {
            return .unavailable(.providerUnavailable)
        }

        let playbackWindows = windows.lazy.filter {
            guard !Task.isCancelled else { return false }
            return booleanAttribute(kAXMainAttribute as CFString, of: $0) == true
                || booleanAttribute(kAXMinimizedAttribute as CFString, of: $0) == true
        }
        guard !playbackWindows.isEmpty else {
            return .unavailable(.providerUnavailable)
        }

        let deadline = ContinuousClock.now + .seconds(2)
        var readControls = false
        for window in playbackWindows.prefix(2) {
            guard !Task.isCancelled, ContinuousClock.now < deadline else { break }
            guard let windowFrame = frame(of: window) else { continue }
            let playbackRegion = CGRect(
                x: windowFrame.minX,
                y: windowFrame.minY,
                width: windowFrame.width,
                height: min(120, windowFrame.height)
            )
            let evidence = evidenceStrings(
                in: window,
                constrainedTo: playbackRegion,
                maximumDepth: 12,
                maximumElements: 500,
                deadline: deadline
            )
            if !evidence.isEmpty { readControls = true }
            if let quality = parseQuality(
                from: evidence,
                providerIdentifier: providerIdentifier
            ) {
                return .verified(quality)
            }
        }

        guard readControls, ContinuousClock.now < deadline else { return .unavailable(.providerUnavailable) }
        return .unavailable(.noPlaybackEvidence)
    }

    nonisolated private static func evidenceStrings(
        in root: AXUIElement,
        constrainedTo region: CGRect,
        maximumDepth: Int,
        maximumElements: Int,
        deadline: ContinuousClock.Instant
    ) -> [String] {
        var queue: [(AXUIElement, Int)] = [(root, 0)]
        var cursor = 0
        var strings: [String] = []

        while !Task.isCancelled, ContinuousClock.now < deadline, cursor < queue.count, cursor < maximumElements {
            let (element, depth) = queue[cursor]
            cursor += 1

            if depth > 0, let elementFrame = frame(of: element), !elementFrame.intersects(region) {
                continue
            }

            let role = stringAttribute(kAXRoleAttribute as CFString, of: element)
            if role == (kAXButtonRole as String) {
                for attribute in [
                    kAXTitleAttribute,
                    kAXDescriptionAttribute,
                    kAXHelpAttribute,
                    kAXValueAttribute,
                    kAXIdentifierAttribute
                ] {
                    if let string = stringAttribute(attribute as CFString, of: element),
                       !string.isEmpty {
                        strings.append(string)
                    }
                }
            }

            guard depth < maximumDepth,
                  let children = arrayAttribute(kAXChildrenAttribute as CFString, of: element) else {
                continue
            }
            queue.append(contentsOf: children.prefix(maximumElements - queue.count).map { ($0, depth + 1) })
        }

        return strings
    }

    nonisolated static func parseQuality(
        from evidence: [String],
        providerIdentifier: String
    ) -> VerifiedAudioQuality? {
        // Match the entire playback badge, excluding settings and availability hints.
        let atmosLabels = AppLanguage.allCases.map { AudioQualityTier.dolbyAtmos.displayName(language: $0) }
        if let label = evidence.first(where: { value in
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return atmosLabels.contains { trimmed.caseInsensitiveCompare($0) == .orderedSame }
        }) {
            return VerifiedAudioQuality(
                tier: .dolbyAtmos, sampleRate: nil, bitDepth: nil, bitRate: nil,
                evidenceDescription: label, providerIdentifier: providerIdentifier
            )
        }

        let joined = evidence.joined(separator: " | ")
        let normalized = joined.folding(
            options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
            locale: .current
        ).lowercased()

        let hiResTerms = [
            "hi-res lossless", "hi res lossless", "high resolution lossless",
            "高解析无损", "高解析度无损", "高分辨率无损"
        ]
        let losslessTerms = ["lossless", "无损", "無損"]

        let tier: AudioQualityTier
        if hiResTerms.contains(where: normalized.contains) {
            tier = .hiResLossless
        } else if losslessTerms.contains(where: normalized.contains) {
            tier = .lossless
        } else {
            return nil
        }

        return VerifiedAudioQuality(
            tier: tier,
            sampleRate: firstInteger(
                in: joined,
                patterns: [#"(?i)(\d{2,3}(?:[.,]\d+)?)\s*kHz"#],
                multiplier: 1_000
            ),
            bitDepth: firstInteger(
                in: joined,
                patterns: [#"(?i)(\d{1,2})\s*[- ]?bit"#, #"(\d{1,2})\s*位"#]
            ),
            bitRate: firstInteger(
                in: joined,
                patterns: [#"(?i)(\d{2,4})\s*kbps"#]
            ),
            evidenceDescription: tier.displayName,
            providerIdentifier: providerIdentifier
        )
    }

    nonisolated private static func firstInteger(
        in text: String,
        patterns: [String],
        multiplier: Double = 1
    ) -> Int? {
        for pattern in patterns {
            guard let expression = try? NSRegularExpression(pattern: pattern),
                  let match = expression.firstMatch(
                    in: text,
                    range: NSRange(text.startIndex..., in: text)
                  ),
                  let range = Range(match.range(at: 1), in: text) else {
                continue
            }
            let value = String(text[range]).replacingOccurrences(of: ",", with: ".")
            if let number = Double(value) {
                return Int((number * multiplier).rounded())
            }
        }
        return nil
    }

    nonisolated private static func stringAttribute(
        _ attribute: CFString,
        of element: AXUIElement
    ) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute, &value) == .success else {
            return nil
        }
        return value as? String
    }

    nonisolated private static func arrayAttribute(
        _ attribute: CFString,
        of element: AXUIElement
    ) -> [AXUIElement]? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute, &value) == .success,
              let values = value as? [AnyObject] else {
            return nil
        }
        return values.compactMap { item in
            guard CFGetTypeID(item) == AXUIElementGetTypeID() else { return nil }
            return (item as! AXUIElement)
        }
    }

    nonisolated private static func booleanAttribute(
        _ attribute: CFString,
        of element: AXUIElement
    ) -> Bool? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute, &value) == .success,
              let number = value as? NSNumber else {
            return nil
        }
        return number.boolValue
    }

    nonisolated private static func frame(of element: AXUIElement) -> CGRect? {
        var positionValue: CFTypeRef?
        var sizeValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            element,
            kAXPositionAttribute as CFString,
            &positionValue
        ) == .success,
        AXUIElementCopyAttributeValue(
            element,
            kAXSizeAttribute as CFString,
            &sizeValue
        ) == .success,
        let positionValue,
        let sizeValue,
        CFGetTypeID(positionValue) == AXValueGetTypeID(),
        CFGetTypeID(sizeValue) == AXValueGetTypeID() else {
            return nil
        }

        var position = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(positionValue as! AXValue, .cgPoint, &position),
              AXValueGetValue(sizeValue as! AXValue, .cgSize, &size) else {
            return nil
        }
        return CGRect(origin: position, size: size)
    }
}
