import AppKit

/// A copy of the bar for full screen, where macOS hides the menu bar until the pointer
/// reaches the top edge. On a Mac with a notch it sits in the black strip beside the notch,
/// which full-screen apps leave empty; on other screens it covers a little of the app.
/// Main thread only.
final class FullScreenBar {
    static var enabled: Bool {
        get { UserDefaults.standard.bool(forKey: "showInFullScreen") }
        set { UserDefaults.standard.set(newValue, forKey: "showInFullScreen") }
    }

    let view = BarView()
    let panel: NSPanel
    private static let padding: CGFloat = 6
    /// Called on a click, with the point under the copy where the menu goes.
    var onClick: ((NSPoint) -> Void)?

    init() {
        panel = TopPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                         backing: .buffered, defer: true)
        // Above the menu bar's level: in full screen a black window at that level fills the
        // strip beside the notch, and would cover this one.
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.isOpaque = false
        panel.hasShadow = false
        panel.backgroundColor = .clear
        // White on black whatever the system theme: the strip beside the notch is black.
        panel.appearance = NSAppearance(named: .darkAqua)
        let back = ClickView()
        back.onClick = { [weak self] in
            guard let self else { return }
            self.onClick?(self.panel.frame.origin)
        }
        back.wantsLayer = true
        back.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.7).cgColor
        back.layer?.cornerRadius = 6
        back.addSubview(view)
        panel.contentView = back
    }

    /// Shows the copy only while the menu bar item itself is out of sight in full screen.
    /// The item can also be hidden on the desktop, when macOS has no room for it; the copy
    /// would then lie over other menu bar items, so full screen is checked too.
    func refresh(item: BarView) {
        guard Self.enabled, let window = item.window, !window.occlusionState.contains(.visible),
              Self.activeSpaceIsFullScreen(), let screen = window.screen ?? NSScreen.main else {
            if panel.isVisible { panel.orderOut(nil) }
            return
        }
        // Exactly over the item, which keeps its place while hidden. The values then do not
        // move when the menu bar slides in, and a click lands on one or the other.
        var bar = window.convertToScreen(item.convert(item.bounds, to: nil))
        // The item's view can be narrower than what it draws, and a window clips.
        bar.size.width = Bar.totalWidth(view.snap, metrics: view.metrics, cpuStyle: view.cpuStyle)
        if !screen.frame.contains(bar) {        // no place of its own yet, or no room for it
            bar.origin = NSPoint(x: screen.frame.maxX - bar.width - 16, y: screen.frame.maxY - bar.height)
        }
        let frame = bar.insetBy(dx: -Self.padding, dy: 0)
        if panel.frame != frame {
            panel.setFrame(frame, display: false)
            view.frame = NSRect(x: Self.padding, y: 0, width: bar.width, height: bar.height)
        }
        if !panel.isVisible { panel.orderFrontRegardless() }
    }

    /// No public call tells a full-screen space from a desktop. These have been stable for
    /// years; they are looked up at run time, so if one goes away the app still starts, and
    /// the item's own visibility decides alone.
    private static let activeSpaceIsFullScreen: () -> Bool = {
        guard let lib = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY),
              let connection = dlsym(lib, "SLSMainConnectionID"),
              let active = dlsym(lib, "SLSGetActiveSpace"),
              let type = dlsym(lib, "SLSSpaceGetType") else { return { true } }
        let mainConnection = unsafeBitCast(connection, to: (@convention(c) () -> Int32).self)
        let activeSpace = unsafeBitCast(active, to: (@convention(c) (Int32) -> UInt64).self)
        let spaceType = unsafeBitCast(type, to: (@convention(c) (Int32, UInt64) -> Int32).self)
        return {
            let c = mainConnection()
            return spaceType(c, activeSpace(c)) == 4
        }
    }()
}

/// Opens the menu on any click, like the menu bar item.
private final class ClickView: NSView {
    var onClick: (() -> Void)?
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { onClick?() }
    override func rightMouseDown(with event: NSEvent) { onClick?() }
}

/// AppKit moves windows out from under the menu bar; this one belongs there.
private final class TopPanel: NSPanel {
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    override var canBecomeKey: Bool { false }
}
