import AppKit
import ApplicationServices

/// Window changes wake the quality reader without requiring continuous AX scans.
@MainActor
final class MusicWindowObserver {
    private var observer: AXObserver?
    private var application: AXUIElement?
    private var windows: [AXUIElement] = []
    private var processID: pid_t?
    private var onChange: (@Sendable () -> Void)?

    func watch(processID: pid_t, onChange: @escaping @Sendable () -> Void) {
        self.onChange = onChange
        if self.processID == processID {
            updateWindows()
            return
        }
        stop()
        self.onChange = onChange
        var newObserver: AXObserver?
        let result = AXObserverCreate(processID, { _, _, _, context in
            guard let context else { return }
            let owner = Unmanaged<MusicWindowObserver>.fromOpaque(context).takeUnretainedValue()
            Task { @MainActor [weak owner] in
                owner?.updateWindows()
                owner?.onChange?()
            }
        }, &newObserver)
        guard result == .success, let newObserver else { return }
        self.processID = processID
        observer = newObserver
        application = AXUIElementCreateApplication(processID)
        if let application {
            AXUIElementSetMessagingTimeout(application, 0.2)
            for name in [kAXWindowCreatedNotification, kAXFocusedWindowChangedNotification] {
                AXObserverAddNotification(newObserver, application, name as CFString,
                                          Unmanaged.passUnretained(self).toOpaque())
            }
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(newObserver), .commonModes)
        updateWindows()
    }

    private func updateWindows() {
        guard let observer, let application else { return }
        for window in windows {
            for name in Self.windowNotifications {
                AXObserverRemoveNotification(observer, window, name as CFString)
            }
        }
        var value: CFTypeRef?
        AXUIElementCopyAttributeValue(application, kAXWindowsAttribute as CFString, &value)
        windows = value as? [AXUIElement] ?? []
        for window in windows {
            for name in Self.windowNotifications {
                AXObserverAddNotification(observer, window, name as CFString,
                                          Unmanaged.passUnretained(self).toOpaque())
            }
        }
    }

    deinit {
        if let observer {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        }
    }

    private static let windowNotifications = [
        kAXUIElementDestroyedNotification, kAXWindowMiniaturizedNotification,
        kAXWindowDeminiaturizedNotification
    ]

    func stop() {
        if let observer {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        }
        observer = nil
        application = nil
        windows.removeAll()
        processID = nil
        onChange = nil
    }
}
