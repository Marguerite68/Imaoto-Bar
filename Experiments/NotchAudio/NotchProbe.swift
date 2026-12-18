import AppKit

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
var panels: [NSPanel] = []
let initial = NSWorkspace.shared.frontmostApplication?.processIdentifier
for screen in NSScreen.screens {
    print("SCREEN", screen.localizedName, "frame", screen.frame, "scale", screen.backingScaleFactor,
          "topInset", screen.safeAreaInsets.top, "left", screen.auxiliaryTopLeftArea as Any,
          "right", screen.auxiliaryTopRightArea as Any)
    guard screen.safeAreaInsets.top > 0,
          let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea else { continue }
    let notch = NSRect(x: left.maxX, y: screen.frame.maxY - screen.safeAreaInsets.top,
                       width: right.minX - left.maxX, height: screen.safeAreaInsets.top)
    let wing: CGFloat = 52
    let panel = NSPanel(contentRect: NSRect(x: notch.minX-wing, y: notch.minY,
                                            width: notch.width+wing*2, height: notch.height),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.level = .statusBar
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = false
    panel.ignoresMouseEvents = true
    let view = NSView(frame: NSRect(origin: .zero, size: panel.frame.size))
    view.wantsLayer = true
    view.layer?.backgroundColor = NSColor.black.cgColor
    view.layer?.cornerRadius = 10
    for (text,x) in [("♫",CGFloat(10)), ("∿",notch.width+wing+14)] {
        let label=NSTextField(labelWithString:text)
        label.font = .systemFont(ofSize: 17)
        label.textColor = .white
        label.frame = NSRect(x:x,y:3,width:30,height:notch.height-5)
        view.addSubview(label)
    }
    panel.contentView = view
    panel.orderFrontRegardless()
    panels.append(panel)
    print("NOTCH",notch,"PANEL",panel.frame,"ignoresMouse",panel.ignoresMouseEvents)
}
RunLoop.current.run(until: Date().addingTimeInterval(8))
print("FOCUS_UNCHANGED",initial == NSWorkspace.shared.frontmostApplication?.processIdentifier)
for panel in panels { panel.orderOut(nil) }
print("PASS: probe windows dismissed",panels.count)
