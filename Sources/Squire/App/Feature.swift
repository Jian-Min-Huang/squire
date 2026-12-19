import AppKit
import SquireKit

/// One of Squire's features (Clipboard History, Snippets, Emoji & Symbols, Voice Input). The app owns the
/// shared pieces (status menu, config.json, hotkeys, Accessibility, panels) and asks each feature
/// for its part.
///
/// Adding a feature: a `<Name>Core` target for its logic, a folder under Features/ with a type
/// conforming to this protocol, a section in `AppConfig`, and a few lines in `AppDelegate` to
/// create it, apply its settings and register its hotkey.
@MainActor
protocol Feature: AnyObject {
    /// Its section in config.json and its context in error.log and the status line.
    var id: String { get }
    /// The status menu's submenu for this feature.
    var menuTitle: String { get }
    var menuSymbol: String { get }
    /// Rebuilt each time the status menu opens, so it shows the current state.
    func menuItems() -> [NSMenuItem]
    /// A one-line summary for the status menu ("12 snippets"), or nil.
    var summary: String? { get }
    /// Accessibility was granted (also called at launch when it already is).
    func accessibilityGranted()
    /// Write anything pending before Squire quits.
    func willTerminate()
}

/// What keeps a feature from working fully, by context, oldest first. The status line shows the
/// first; every new or changed problem goes to error.log once.
@MainActor
final class ProblemCenter {
    private(set) var problems: [(context: String, message: String)] = []
    var onChange: (() -> Void)?

    /// Records `message` for `context`, replacing its previous one; nil clears it.
    func set(_ context: String, _ message: String?) {
        let existing = problems.first { $0.context == context }?.message
        guard existing != message else { return }
        problems.removeAll { $0.context == context }
        if let message {
            print("Error (\(context)): \(message)")
            ErrorLog.append(context: context, message: message)
            problems.append((context, message))
        }
        onChange?()
    }

    func message(for context: String) -> String? {
        problems.first { $0.context == context }?.message
    }
}

/// A menu item that runs a closure, so features build their menus without selectors.
final class ActionMenuItem: NSMenuItem {
    private let handler: @MainActor () -> Void

    init(_ title: String, symbol: String? = nil, keyEquivalent: String = "", handler: @escaping @MainActor () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(fire), keyEquivalent: keyEquivalent)
        target = self
        if let symbol {
            image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
                .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 14, weight: .regular))
        }
    }

    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// Menus run their actions on the main thread.
    @objc private func fire() {
        let handler = handler
        MainActor.assumeIsolated { handler() }
    }
}

@MainActor
enum MenuStyle {
    // "On" marks are green rather than the accent color: the menu's hover highlight is the accent
    // color, so an accent-tinted symbol would vanish under the pointer. As in EmojiPicker.

    /// A switched-on toggle (Launch at Login, Expand Keywords).
    static func enabledImage() -> NSImage? {
        PanelStyle.symbol("checkmark.circle.fill", color: .systemGreen)
    }

    /// The one chosen item in a single-choice submenu.
    static func selectedImage() -> NSImage? {
        PanelStyle.symbol("circle.inset.filled", color: .systemGreen)
    }

    /// Each item's mark in a multi-select submenu (Voice Commands).
    static func checkboxImage(checked: Bool) -> NSImage? {
        checked
            ? PanelStyle.symbol("checkmark.square.fill", color: .systemGreen)
            : PanelStyle.symbol("square")
    }

    static func infoImage() -> NSImage? {
        PanelStyle.symbol("info.circle", color: .systemGray)
    }

    static func disabledNote(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    /// Shows a message from a menu action. Hands focus back to the previous app afterwards, so a
    /// paste lands there.
    static func showAlert(_ title: String, _ message: String, style: NSAlert.Style = .informational) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.alertStyle = style
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
        NSApp.hide(nil)
    }

    /// Asks before something that can't be undone. Returns whether the user agreed.
    static func confirm(_ title: String, _ message: String, button: String) -> Bool {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.alertStyle = .warning
        alert.addButton(withTitle: button)
        alert.addButton(withTitle: "Cancel")
        alert.buttons.first?.hasDestructiveAction = true
        NSApp.activate(ignoringOtherApps: true)
        let agreed = alert.runModal() == .alertFirstButtonReturn
        NSApp.hide(nil)
        return agreed
    }
}
