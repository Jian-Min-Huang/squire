import AppKit

/// Borderless floating panel that takes keyboard focus without activating Squire, so the app the
/// user was typing in stays frontmost and gets focus back as soon as the panel closes. Every
/// Squire panel (Clipboard & Snippets now, Emoji later) is one of these.
final class SquirePanel: NSPanel {
    /// Gets ⌘ and ⌃ shortcuts before the field editor and the main menu; returns whether it
    /// handled one. Not called while an input method is composing.
    var shortcutHandler: ((NSEvent) -> Bool)?

    init(size: NSSize) {
        super.init(
            contentRect: NSRect(origin: .zero, size: size),
            // .nonactivatingPanel must be set at creation; changing it later doesn't reach the window server.
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isFloatingPanel = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isMovableByWindowBackground = true
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        animationBehavior = .utilityWindow
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    /// An input method that is composing owns the keyboard until it commits.
    private var isComposing: Bool {
        (firstResponder as? NSTextView)?.hasMarkedText() ?? false
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if !isComposing, shortcutHandler?(event) == true {
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    /// ⌃ shortcuts (⌃X) don't always arrive as key equivalents; catch them before the field editor.
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, event.modifierFlags.contains(.control), !event.modifierFlags.contains(.command),
           !isComposing, shortcutHandler?(event) == true {
            return
        }
        super.sendEvent(event)
    }
}

/// Shows a `SquirePanel` on the screen under the mouse and hides it when it loses focus.
@MainActor
final class PanelHost: NSObject, NSWindowDelegate {
    let panel: SquirePanel
    /// Called after the panel hides, whatever the reason.
    var onHide: (() -> Void)?

    init(content: NSViewController, size: NSSize) {
        panel = SquirePanel(size: size)
        super.init()
        panel.contentViewController = content
        panel.setContentSize(size)
        panel.delegate = self
    }

    var isVisible: Bool { panel.isVisible }

    func show() {
        positionOnActiveScreen()
        panel.makeKeyAndOrderFront(nil)
    }

    func hide() {
        guard panel.isVisible else { return }
        panel.orderOut(nil)
        onHide?()
    }

    /// Horizontally centred on the screen under the mouse, in its upper part, like Spotlight.
    private func positionOnActiveScreen() {
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main
        else { return }
        let visible = screen.visibleFrame
        let size = panel.frame.size
        let x = visible.midX - size.width / 2
        let top = visible.maxY - visible.height * 0.18
        let y = max(visible.minY, top - size.height)
        panel.setFrameOrigin(NSPoint(x: x.rounded(), y: y.rounded()))
    }

    func windowDidResignKey(_ notification: Notification) {
        // A menu opened from the panel (⌘K) doesn't take key status; anything else closes it.
        hide()
    }
}

@MainActor
enum PanelStyle {
    /// The rounded, translucent background every Squire panel uses.
    static func makeBackground(size: NSSize) -> NSVisualEffectView {
        let view = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
        view.material = .popover
        view.blendingMode = .behindWindow
        view.state = .active
        view.maskImage = roundedMask(radius: 16)
        return view
    }

    static func roundedMask(radius: CGFloat) -> NSImage {
        let edge = radius * 2 + 1
        let image = NSImage(size: NSSize(width: edge, height: edge), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }

    static func separator() -> NSBox {
        let box = NSBox()
        box.boxType = .separator
        box.translatesAutoresizingMaskIntoConstraints = false
        return box
    }

    static func symbol(_ name: String, size: CGFloat = 14, color: NSColor? = nil) -> NSImage? {
        var config = NSImage.SymbolConfiguration(pointSize: size, weight: .regular)
        if let color {
            config = config.applying(NSImage.SymbolConfiguration(paletteColors: [color]))
        }
        return NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config)
    }
}
