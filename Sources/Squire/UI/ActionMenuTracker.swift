import AppKit
import Carbon.HIToolbox

/// Delegate of a ⌘K menu that makes Return run the item picked with the arrow keys or the mouse.
///
/// With real key presses, macOS 26's menu tracking doesn't do that here: on Return's key down it
/// moves the highlight to Paste, and on the key up it sends Paste's action (seen in a trace, with
/// ABC and with Zhuyin; events posted with `NSApp.postEvent` don't do it, and it isn't Paste's ↵
/// key equivalent). So the item picked before Return is remembered (highlight changes made by
/// Return don't count), and the menu's action handler runs `itemToRun(for:)` instead of the item
/// AppKit sent. With nothing picked, Return keeps running what AppKit chose: Paste.
@MainActor
final class ActionMenuTracker: NSObject, NSMenuDelegate {
    private weak var picked: NSMenuItem?

    func menuWillOpen(_ menu: NSMenu) {
        picked = nil
    }

    func menu(_ menu: NSMenu, willHighlight item: NSMenuItem?) {
        guard !Self.isReturn(NSApp.currentEvent) else { return }
        picked = item
    }

    /// The item Return was meant for when AppKit sent `sender`'s action because of Return.
    func itemToRun(for sender: NSMenuItem) -> NSMenuItem {
        guard Self.isReturn(NSApp.currentEvent), let picked, picked !== sender,
              picked.menu === sender.menu, picked.action == sender.action, picked.isEnabled
        else { return sender }
        return picked
    }

    private static func isReturn(_ event: NSEvent?) -> Bool {
        guard let event, event.type == .keyDown || event.type == .keyUp else { return false }
        return event.keyCode == UInt16(kVK_Return) || event.keyCode == UInt16(kVK_ANSI_KeypadEnter)
    }
}
