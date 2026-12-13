import AppKit
import Carbon.HIToolbox

/// A key plus modifiers. One type serves global hotkeys (Carbon) and shortcuts inside panels
/// (NSEvent), so every feature declares its keys the same way.
struct KeyShortcut: Equatable, Sendable {
    enum Key: Equatable, Sendable {
        /// A character key, with its key code on an ANSI keyboard for when an input method's layout
        /// (Zhuyin, Pinyin…) reports another character for it.
        case character(String, keyCode: UInt16)
        case returnKey
        case tab
        case space
        case delete
        case escape
        case upArrow
        case downArrow
    }

    let key: Key
    let modifiers: NSEvent.ModifierFlags

    init(_ key: Key, _ modifiers: NSEvent.ModifierFlags = []) {
        self.key = key
        self.modifiers = modifiers.intersection(Self.relevantModifiers)
    }

    /// A letter, digit or punctuation key, e.g. `.character("v", [.shift, .command])`.
    static func character(_ character: Character, _ modifiers: NSEvent.ModifierFlags) -> KeyShortcut {
        let text = String(character).lowercased()
        return KeyShortcut(.character(text, keyCode: ansiKeyCodes[text] ?? UInt16.max), modifiers)
    }

    private static let relevantModifiers: NSEvent.ModifierFlags = [.control, .option, .shift, .command]

    // MARK: Display

    /// "⇧⌘V", "⌃X", "⌘↵", in Apple's modifier order.
    var displayString: String {
        var text = ""
        if modifiers.contains(.control) { text += "⌃" }
        if modifiers.contains(.option) { text += "⌥" }
        if modifiers.contains(.shift) { text += "⇧" }
        if modifiers.contains(.command) { text += "⌘" }
        switch key {
        case .character(let character, _): text += character.uppercased()
        case .returnKey:                   text += "↵"
        case .tab:                         text += "⇥"
        case .space:                       text += "Space"
        case .delete:                      text += "⌫"
        case .escape:                      text += "⎋"
        case .upArrow:                     text += "↑"
        case .downArrow:                   text += "↓"
        }
        return text
    }

    /// For `NSMenuItem.keyEquivalent`, so menus show the shortcut.
    var menuKeyEquivalent: String {
        switch key {
        case .character(let character, _): return character
        case .returnKey:                   return "\r"
        case .tab:                         return "\t"
        case .space:                       return " "
        case .delete:                      return String(UnicodeScalar(UInt8(8)))
        case .escape:                      return String(UnicodeScalar(UInt8(27)))
        case .upArrow:                     return String(Character(UnicodeScalar(UInt32(NSUpArrowFunctionKey))!))
        case .downArrow:                   return String(Character(UnicodeScalar(UInt32(NSDownArrowFunctionKey))!))
        }
    }

    // MARK: Matching

    var keyCode: UInt16 {
        switch key {
        case .character(_, let keyCode): return keyCode
        case .returnKey:                 return UInt16(kVK_Return)
        case .tab:                       return UInt16(kVK_Tab)
        case .space:                     return UInt16(kVK_Space)
        case .delete:                    return UInt16(kVK_Delete)
        case .escape:                    return UInt16(kVK_Escape)
        case .upArrow:                   return UInt16(kVK_UpArrow)
        case .downArrow:                 return UInt16(kVK_DownArrow)
        }
    }

    /// Matches the character first, so other Latin layouts (Dvorak) work by letter, and falls back
    /// to the key position when an input method reports a non-Latin character.
    func matches(_ event: NSEvent) -> Bool {
        guard event.type == .keyDown,
              event.modifierFlags.intersection(Self.relevantModifiers) == modifiers else { return false }
        switch key {
        case .character(let wanted, let keyCode):
            let character = event.charactersIgnoringModifiers?.lowercased() ?? ""
            let isLatin = character.unicodeScalars.allSatisfy(\.isASCII)
            return character == wanted || (!isLatin && event.keyCode == keyCode)
        case .returnKey:
            return event.keyCode == UInt16(kVK_Return) || event.keyCode == UInt16(kVK_ANSI_KeypadEnter)
        default:
            return event.keyCode == keyCode
        }
    }

    /// For Carbon's `RegisterEventHotKey`.
    var carbonModifiers: UInt32 {
        var flags: UInt32 = 0
        if modifiers.contains(.control) { flags |= UInt32(controlKey) }
        if modifiers.contains(.option) { flags |= UInt32(optionKey) }
        if modifiers.contains(.shift) { flags |= UInt32(shiftKey) }
        if modifiers.contains(.command) { flags |= UInt32(cmdKey) }
        return flags
    }

    private static let ansiKeyCodes: [String: UInt16] = [
        "a": UInt16(kVK_ANSI_A), "b": UInt16(kVK_ANSI_B), "c": UInt16(kVK_ANSI_C), "d": UInt16(kVK_ANSI_D),
        "e": UInt16(kVK_ANSI_E), "f": UInt16(kVK_ANSI_F), "g": UInt16(kVK_ANSI_G), "h": UInt16(kVK_ANSI_H),
        "i": UInt16(kVK_ANSI_I), "j": UInt16(kVK_ANSI_J), "k": UInt16(kVK_ANSI_K), "l": UInt16(kVK_ANSI_L),
        "m": UInt16(kVK_ANSI_M), "n": UInt16(kVK_ANSI_N), "o": UInt16(kVK_ANSI_O), "p": UInt16(kVK_ANSI_P),
        "q": UInt16(kVK_ANSI_Q), "r": UInt16(kVK_ANSI_R), "s": UInt16(kVK_ANSI_S), "t": UInt16(kVK_ANSI_T),
        "u": UInt16(kVK_ANSI_U), "v": UInt16(kVK_ANSI_V), "w": UInt16(kVK_ANSI_W), "x": UInt16(kVK_ANSI_X),
        "y": UInt16(kVK_ANSI_Y), "z": UInt16(kVK_ANSI_Z),
        "0": UInt16(kVK_ANSI_0), "1": UInt16(kVK_ANSI_1), "2": UInt16(kVK_ANSI_2), "3": UInt16(kVK_ANSI_3),
        "4": UInt16(kVK_ANSI_4), "5": UInt16(kVK_ANSI_5), "6": UInt16(kVK_ANSI_6), "7": UInt16(kVK_ANSI_7),
        "8": UInt16(kVK_ANSI_8), "9": UInt16(kVK_ANSI_9),
        ".": UInt16(kVK_ANSI_Period), ",": UInt16(kVK_ANSI_Comma), "/": UInt16(kVK_ANSI_Slash),
        ";": UInt16(kVK_ANSI_Semicolon), "'": UInt16(kVK_ANSI_Quote), "[": UInt16(kVK_ANSI_LeftBracket),
        "]": UInt16(kVK_ANSI_RightBracket), "-": UInt16(kVK_ANSI_Minus), "=": UInt16(kVK_ANSI_Equal),
    ]
}
