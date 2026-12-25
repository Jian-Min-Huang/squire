import Foundation

/// What placeholders need from outside: the clipboard, other snippets, the clock.
public protocol PlaceholderEnvironment {
    /// The text on the clipboard now (offset 0), or the text copied `offset` text copies earlier.
    func clipboardText(offset: Int) -> String?
    /// The raw text of the snippet with this name, for `{snippet name="…"}`.
    func snippetText(named name: String) -> String?
    var now: Date { get }
    /// Its locale and time zone format dates.
    var calendar: Calendar { get }
    func makeUUID() -> String
}

/// A snippet's text with its placeholders filled in.
public struct ExpandedSnippet: Equatable, Sendable {
    public var text: String
    /// How many characters follow `{cursor}`: how far to move the caret back after pasting.
    /// Nil when the snippet has no `{cursor}`.
    public var charactersAfterCursor: Int?

    public init(text: String, charactersAfterCursor: Int? = nil) {
        self.text = text
        self.charactersAfterCursor = charactersAfterCursor
    }
}

/// Dynamic placeholders, in Raycast's syntax, with Alfred's short forms too:
///
/// - `{clipboard}`, `{clipboard offset=1}` (Alfred `{clipboard:1}`): the clipboard's text, or the
///   text copied that many copies before it.
/// - `{date}`, `{time}`, `{datetime}`, `{day}`: now, in the user's locale. `format="yyyy-MM-dd"`
///   takes a date pattern; `offset="+3d"` moves the date (`y M w d h m s`, a sign carries to the
///   parts after it: `-1d 2h`). `style="short"` (short, medium, long, full) except on `{day}`,
///   which is always the full weekday name. Alfred's `{date:short}` and `{date:EEEE}` also work.
/// - `{uuid}`: a new UUID.
/// - `{cursor}`: where the caret ends up after pasting (only the first one counts).
/// - `{snippet name="Signature"}` (Alfred-style `{snippet:Signature}`): another snippet's text,
///   nested up to `maxNestingDepth` levels.
/// - Modifiers after `|`: `uppercase`, `lowercase`, `trim`, `percent-encode`, `json-stringify`,
///   e.g. `{clipboard | trim | uppercase}`.
///
/// Anything else in braces, or a placeholder with an unknown argument or modifier, stays as typed,
/// so text like `{"a": 1}` needs no escaping and a typo shows up in the output.
public enum PlaceholderRenderer {
    public static let maxNestingDepth = 5

    /// For the editor's Insert Placeholder menu.
    public static let catalog: [(title: String, template: String)] = [
        ("Clipboard Text", "{clipboard}"),
        ("Previous Clipboard Text", "{clipboard offset=1}"),
        ("Cursor Position", "{cursor}"),
        ("Date", "{date}"),
        ("Time", "{time}"),
        ("Date and Time", "{datetime}"),
        ("Weekday", "{day}"),
        ("Custom Date Format", "{date format=\"yyyy-MM-dd\"}"),
        ("Date in 7 Days", "{date offset=\"+7d\"}"),
        ("UUID", "{uuid}"),
        ("Another Snippet", "{snippet name=\"\"}"),
    ]

    public static func expand(_ text: String, in environment: some PlaceholderEnvironment) -> ExpandedSnippet {
        var renderer = Renderer(environment: environment)
        let output = renderer.render(text, depth: 0, visiting: [])
        guard let cursor = renderer.cursorPosition else { return ExpandedSnippet(text: output) }
        return ExpandedSnippet(text: output, charactersAfterCursor: output.count - cursor)
    }

    /// Whether `text` uses any placeholder, e.g. to show an expanded preview.
    public static func containsPlaceholders(_ text: String) -> Bool {
        Parser.parse(text).contains { if case .placeholder = $0 { return true } else { return false } }
    }
}

// MARK: - Parsing

struct Placeholder: Equatable {
    enum Kind: String {
        case clipboard, date, time, datetime, day, uuid, cursor, snippet
    }

    enum Modifier: String {
        case uppercase, lowercase, trim
        case percentEncode = "percent-encode"
        case jsonStringify = "json-stringify"
    }

    let kind: Kind
    let arguments: [String: String]
    let modifiers: [Modifier]
    /// As typed, for when it can't be filled in.
    let raw: String
}

enum Segment: Equatable {
    case literal(String)
    case placeholder(Placeholder)
}

enum Parser {
    static func parse(_ text: String) -> [Segment] {
        var segments: [Segment] = []
        var literal = ""
        var index = text.startIndex
        while index < text.endIndex {
            if text[index] == "{", let (placeholder, end) = placeholder(in: text, at: index) {
                if !literal.isEmpty {
                    segments.append(.literal(literal))
                    literal = ""
                }
                segments.append(.placeholder(placeholder))
                index = end
            } else {
                literal.append(text[index])
                index = text.index(after: index)
            }
        }
        if !literal.isEmpty {
            segments.append(.literal(literal))
        }
        return segments
    }

    /// The placeholder whose `{` is at `start`, and the index after its `}`.
    private static func placeholder(in text: String, at start: String.Index) -> (Placeholder, String.Index)? {
        // Find the closing brace outside quotes, giving up at a line break or another `{`.
        var index = text.index(after: start)
        var inQuotes = false
        var escaped = false
        var length = 0
        while index < text.endIndex {
            let character = text[index]
            length += 1
            if length > 500 || character.isNewline { return nil }
            if inQuotes {
                if escaped { escaped = false }
                else if character == "\\" { escaped = true }
                else if character == "\"" { inQuotes = false }
            } else if character == "\"" {
                inQuotes = true
            } else if character == "{" {
                return nil
            } else if character == "}" {
                break
            }
            index = text.index(after: index)
        }
        guard index < text.endIndex else { return nil }
        let inner = String(text[text.index(after: start)..<index])
        let raw = String(text[start...index])
        guard let placeholder = parseInner(inner, raw: raw) else { return nil }
        return (placeholder, text.index(after: index))
    }

    private static func parseInner(_ inner: String, raw: String) -> Placeholder? {
        var scanner = CharacterScanner(Array(inner))
        scanner.skipSpaces()
        guard let name = scanner.identifier(), let kind = Placeholder.Kind(rawValue: name) else { return nil }
        var arguments: [String: String] = [:]
        var colonArgument: String?
        if scanner.peek == ":" {
            scanner.advance()
            let value = scanner.take { !$0.isWhitespace && $0 != "|" }
            guard !value.isEmpty else { return nil }
            colonArgument = value
        }
        var modifiers: [Placeholder.Modifier] = []
        while true {
            scanner.skipSpaces()
            guard let next = scanner.peek else { break }
            if next == "|" {
                scanner.advance()
                scanner.skipSpaces()
                guard let name = scanner.identifier(), let modifier = Placeholder.Modifier(rawValue: name) else { return nil }
                modifiers.append(modifier)
                continue
            }
            // Arguments come before modifiers.
            guard modifiers.isEmpty, let key = scanner.identifier(), scanner.peek == "=" else { return nil }
            scanner.advance()
            guard let value = scanner.value(), arguments[key] == nil else { return nil }
            arguments[key] = value
        }
        guard let resolved = validate(kind, arguments: arguments, colonArgument: colonArgument) else { return nil }
        return Placeholder(kind: kind, arguments: resolved, modifiers: modifiers, raw: raw)
    }

    /// Checks the arguments a kind takes, folding Alfred's `:argument` into them.
    private static func validate(_ kind: Placeholder.Kind, arguments: [String: String], colonArgument: String?) -> [String: String]? {
        var arguments = arguments
        func allow(_ keys: Set<String>) -> Bool { Set(arguments.keys).isSubset(of: keys) }
        switch kind {
        case .clipboard:
            if let colonArgument {
                guard arguments["offset"] == nil else { return nil }
                arguments["offset"] = colonArgument
            }
            guard allow(["offset"]) else { return nil }
            if let offset = arguments["offset"], Int(offset).map({ $0 >= 0 }) != true { return nil }
        case .date, .time, .datetime, .day:
            if let colonArgument {
                if DateStyleName(rawValue: colonArgument) != nil {
                    arguments["style"] = colonArgument
                } else {
                    guard arguments["format"] == nil else { return nil }
                    arguments["format"] = colonArgument
                }
            }
            // `{day}` is always the full weekday name, so a style would do nothing.
            guard allow(kind == .day ? ["format", "offset"] : ["format", "offset", "style"]) else { return nil }
            if let offset = arguments["offset"], DateOffset.parse(offset) == nil { return nil }
            if arguments["format"]?.isEmpty == true { return nil }
        case .uuid, .cursor:
            guard colonArgument == nil, arguments.isEmpty else { return nil }
        case .snippet:
            if let colonArgument {
                guard arguments["name"] == nil else { return nil }
                arguments["name"] = colonArgument
            }
            guard allow(["name"]), let name = arguments["name"], !name.isEmpty else { return nil }
        }
        return arguments
    }
}

/// Reads a placeholder's inside character by character.
private struct CharacterScanner {
    let characters: [Character]
    var position = 0

    init(_ characters: [Character]) {
        self.characters = characters
    }

    var peek: Character? { position < characters.count ? characters[position] : nil }

    mutating func advance() { position += 1 }

    mutating func skipSpaces() {
        while let character = peek, character.isWhitespace { advance() }
    }

    mutating func take(while condition: (Character) -> Bool) -> String {
        var result = ""
        while let character = peek, condition(character) {
            result.append(character)
            advance()
        }
        return result
    }

    /// A name: a letter, then letters, digits, `-` or `_`.
    mutating func identifier() -> String? {
        guard let first = peek, first.isLetter, first.isASCII else { return nil }
        return take { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }
    }

    /// A quoted value (`\"` and `\\` escapes) or a bare one up to a space or `|`.
    mutating func value() -> String? {
        guard peek == "\"" else {
            let bare = take { !$0.isWhitespace && $0 != "|" && $0 != "\"" }
            return bare.isEmpty ? nil : bare
        }
        advance()
        var result = ""
        while let character = peek {
            advance()
            switch character {
            case "\\":
                guard let escaped = peek else { return nil }
                result.append(escaped)
                advance()
            case "\"":
                return result
            default:
                result.append(character)
            }
        }
        return nil
    }
}

// MARK: - Dates

enum DateStyleName: String {
    case short, medium, long, full

    var style: DateFormatter.Style {
        switch self {
        case .short:  return .short
        case .medium: return .medium
        case .long:   return .long
        case .full:   return .full
        }
    }
}

/// `+3d`, `-1w 2h`, `1M`: a sign carries to the parts after it.
enum DateOffset {
    static func parse(_ text: String) -> DateComponents? {
        var components = DateComponents()
        var sign = 1
        var scanner = CharacterScanner(Array(text))
        var found = false
        while true {
            scanner.skipSpaces()
            guard let next = scanner.peek else { break }
            if next == "+" || next == "-" {
                sign = next == "-" ? -1 : 1
                scanner.advance()
                scanner.skipSpaces()
            }
            let digits = scanner.take { $0.isASCII && $0.isNumber }
            guard let number = Int(digits) else { return nil }
            scanner.skipSpaces()
            guard let unit = scanner.peek else { return nil }
            scanner.advance()
            let value = sign * number
            switch unit {
            case "y": components.year = (components.year ?? 0) + value
            case "M": components.month = (components.month ?? 0) + value
            case "w": components.day = (components.day ?? 0) + 7 * value
            case "d": components.day = (components.day ?? 0) + value
            case "h": components.hour = (components.hour ?? 0) + value
            case "m": components.minute = (components.minute ?? 0) + value
            case "s": components.second = (components.second ?? 0) + value
            default: return nil
            }
            found = true
        }
        return found ? components : nil
    }
}

// MARK: - Rendering

private struct Renderer<Environment: PlaceholderEnvironment> {
    let environment: Environment
    /// Characters before the first `{cursor}` of the top-level snippet.
    var cursorPosition: Int?

    init(environment: Environment) {
        self.environment = environment
    }

    mutating func render(_ text: String, depth: Int, visiting: Set<String>) -> String {
        var output = ""
        for segment in Parser.parse(text) {
            switch segment {
            case .literal(let literal):
                output += literal
            case .placeholder(let placeholder):
                if placeholder.kind == .cursor {
                    // Nested snippets' cursors don't count; only the first one does.
                    if depth == 0, cursorPosition == nil {
                        cursorPosition = output.count
                    }
                    continue
                }
                output += value(of: placeholder, depth: depth, visiting: visiting)
            }
        }
        return output
    }

    private mutating func value(of placeholder: Placeholder, depth: Int, visiting: Set<String>) -> String {
        var value: String
        switch placeholder.kind {
        case .clipboard:
            let offset = placeholder.arguments["offset"].flatMap(Int.init) ?? 0
            value = environment.clipboardText(offset: offset) ?? ""
        case .date, .time, .datetime, .day:
            value = formatDate(placeholder)
        case .uuid:
            value = environment.makeUUID()
        case .snippet:
            let name = placeholder.arguments["name"] ?? ""
            guard depth < PlaceholderRenderer.maxNestingDepth, !visiting.contains(name),
                  let text = environment.snippetText(named: name)
            else { return placeholder.raw }
            value = render(text, depth: depth + 1, visiting: visiting.union([name]))
        case .cursor:
            value = ""
        }
        for modifier in placeholder.modifiers {
            value = apply(modifier, to: value)
        }
        return value
    }

    private func formatDate(_ placeholder: Placeholder) -> String {
        let calendar = environment.calendar
        var date = environment.now
        if let offset = placeholder.arguments["offset"].flatMap(DateOffset.parse) {
            date = calendar.date(byAdding: offset, to: date) ?? date
        }
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = calendar.locale ?? Locale.current
        formatter.timeZone = calendar.timeZone
        if let format = placeholder.arguments["format"] {
            formatter.dateFormat = format
            return formatter.string(from: date)
        }
        let style = placeholder.arguments["style"].flatMap(DateStyleName.init)?.style
        switch placeholder.kind {
        case .date:
            formatter.dateStyle = style ?? .medium
            formatter.timeStyle = .none
        case .time:
            formatter.dateStyle = .none
            formatter.timeStyle = style ?? .short
        case .datetime:
            formatter.dateStyle = style ?? .medium
            formatter.timeStyle = style ?? .short
        default:
            formatter.setLocalizedDateFormatFromTemplate("EEEE")
        }
        return formatter.string(from: date)
    }

    private func apply(_ modifier: Placeholder.Modifier, to value: String) -> String {
        switch modifier {
        case .uppercase:
            return value.uppercased()
        case .lowercase:
            return value.lowercased()
        case .trim:
            return value.trimmingCharacters(in: .whitespacesAndNewlines)
        case .percentEncode:
            var unreserved = CharacterSet.alphanumerics.intersection(CharacterSet(charactersIn: Unicode.Scalar(0)...Unicode.Scalar(127)))
            unreserved.insert(charactersIn: "-._~")
            return value.addingPercentEncoding(withAllowedCharacters: unreserved) ?? value
        case .jsonStringify:
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.withoutEscapingSlashes]
            return (try? encoder.encode(value)).map { String(decoding: $0, as: UTF8.self) } ?? value
        }
    }
}
