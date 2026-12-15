import AppKit

/// The picker's actions and their shortcuts, following Raycast's action panel. ⌘K lists them in a
/// menu; the shortcuts work without opening it.
enum EmojiCommand: CaseIterable {
    case paste
    case copyUnicode
    case togglePin
    case movePinUp
    case movePinDown
    case editKeywords
    case resetRanking
    case copySection
    case showActions

    /// The ⌘K menu, separators between groups. `showActions` itself isn't listed.
    static let menuGroups: [[EmojiCommand]] = [
        [.paste, .copyUnicode],
        [.togglePin, .movePinUp, .movePinDown],
        [.editKeywords, .resetRanking, .copySection],
    ]

    /// Nil for commands that are only in the ⌘K menu.
    var shortcut: KeyShortcut? {
        switch self {
        case .paste:                      return KeyShortcut(.returnKey)
        case .copyUnicode:                return .character("c", [.option, .shift, .command])
        case .togglePin:                  return .character(".", .command)
        case .movePinUp:                  return KeyShortcut(.upArrow, [.option, .command])
        case .movePinDown:                return KeyShortcut(.downArrow, [.option, .command])
        case .editKeywords:               return .character("e", .command)
        case .resetRanking, .copySection: return nil
        case .showActions:                return .character("k", .command)
        }
    }

    /// The command a shortcut event stands for. Plain Return isn't matched: it reaches the picker
    /// through the search field's `insertNewline`, after any input method has had it.
    static func matching(_ event: NSEvent) -> EmojiCommand? {
        allCases.first { $0 != .paste && $0.shortcut?.matches(event) == true }
    }
}
