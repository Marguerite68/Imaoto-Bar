import AppKit

struct ImmersiveDisplay: Identifiable, Equatable {
    let id: String
    let name: String
    let layout: NotchLayout

    @MainActor static var connected: [Self] {
        NSScreen.screens.compactMap { screen in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
                  let layout = NotchLayout(screen: screen.frame, top: screen.safeAreaInsets.top,
                                           left: screen.auxiliaryTopLeftArea, right: screen.auxiliaryTopRightArea)
                    ?? NotchLayout(transparentScreen: screen.frame, menuHeight: screen.frame.maxY - screen.visibleFrame.maxY)
            else { return nil }
            let id = CGDisplayCreateUUIDFromDisplayID(number.uint32Value).map {
                CFUUIDCreateString(nil, $0.takeRetainedValue()) as String
            } ?? number.stringValue
            return Self(id: id, name: screen.localizedName, layout: layout)
        }
    }

    // The first screen is the primary display. A temporary fallback never
    // overwrites the choices for displays that might reconnect later.
    static func enabled(_ displays: [Self], excluding disabled: Set<String>) -> [Self] {
        let selected = displays.filter { !disabled.contains($0.id) }
        return selected.isEmpty ? Array(displays.prefix(1)) : selected
    }

    static func updating(_ displays: [Self], disabled: Set<String>, id: String, enabled: Bool) -> Set<String> {
        let active = Self.enabled(displays, excluding: disabled)
        guard displays.contains(where: { $0.id == id }) else { return disabled }
        if enabled { return disabled.subtracting([id]) }
        guard active.count > 1 else { return disabled }
        return disabled.union([id])
    }
}
