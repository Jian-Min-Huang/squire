import Foundation
import SquireKit

public struct Snippet: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public var name: String
    /// Typed anywhere to expand the snippet; empty for none.
    public var keyword: String
    /// May contain placeholders, see `PlaceholderRenderer`.
    public var text: String
    public var pinned: Bool
    public var created: TimeInterval
    public var modified: TimeInterval

    public init(
        id: String = UUID().uuidString,
        name: String,
        keyword: String = "",
        text: String,
        pinned: Bool = false,
        created: TimeInterval,
        modified: TimeInterval
    ) {
        self.id = id
        self.name = name
        self.keyword = keyword
        self.text = text
        self.pinned = pinned
        self.created = created
        self.modified = modified
    }

    enum CodingKeys: String, CodingKey {
        case id, name, keyword, text, pinned, created, modified
    }

    /// Only `name` and `text` are required, so snippets can be added to snippets.json by hand.
    /// Unknown keys are ignored: the file may be shared with a newer Squire on another Mac.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        name = try container.decode(String.self, forKey: .name)
        keyword = try container.decodeIfPresent(String.self, forKey: .keyword) ?? ""
        text = try container.decode(String.self, forKey: .text)
        pinned = try container.decodeIfPresent(Bool.self, forKey: .pinned) ?? false
        created = try container.decodeIfPresent(TimeInterval.self, forKey: .created) ?? 0
        modified = try container.decodeIfPresent(TimeInterval.self, forKey: .modified) ?? created
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        if !keyword.isEmpty {
            try container.encode(keyword, forKey: .keyword)
        }
        try container.encode(text, forKey: .text)
        if pinned {
            try container.encode(true, forKey: .pinned)
        }
        try container.encode(created, forKey: .created)
        try container.encode(modified, forKey: .modified)
    }
}

/// Why a snippet can't be saved as entered, worded for the editor.
public enum SnippetValidationError: LocalizedError, Equatable {
    case emptyName
    case keywordHasWhitespace
    case keywordTooLong(maximum: Int)
    case duplicateKeyword(usedBy: String)

    public var errorDescription: String? {
        switch self {
        case .emptyName:                     return "Give the snippet a name."
        case .keywordHasWhitespace:          return "A keyword can't contain spaces or line breaks."
        case .keywordTooLong(let maximum):   return "A keyword can be at most \(maximum) characters long."
        case .duplicateKeyword(let usedBy):  return "“\(usedBy)” already uses this keyword."
        }
    }
}

/// Every snippet, in the order they were added. Kept in snippets.json.
public struct SnippetLibrary: Codable, Equatable, Sendable {
    /// The typed-keys buffer is this long, so longer keywords could never be typed.
    public static let maxKeywordLength = 48

    public private(set) var snippets: [Snippet]

    public init(snippets: [Snippet] = []) {
        self.snippets = snippets
    }

    enum CodingKeys: String, CodingKey {
        case snippets
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        snippets = try container.decodeIfPresent([Snippet].self, forKey: .snippets) ?? []
    }

    public func snippet(id: String) -> Snippet? {
        snippets.first { $0.id == id }
    }

    /// For `{snippet name="…"}`: an exact name first, then one that differs only in case.
    public func snippet(named name: String) -> Snippet? {
        snippets.first { $0.name == name }
            ?? snippets.first { $0.name.compare(name, options: [.caseInsensitive, .widthInsensitive]) == .orderedSame }
    }

    /// Snippets by keyword, for expansion. When two share a keyword (a hand edit), the first wins.
    public var keywordMap: [String: Snippet] {
        var map: [String: Snippet] = [:]
        for snippet in snippets where !snippet.keyword.isEmpty && map[snippet.keyword] == nil {
            map[snippet.keyword] = snippet
        }
        return map
    }

    /// Checks what the editor is about to save; `id` is the snippet being edited, if any.
    public func validate(name: String, keyword: String, excluding id: String? = nil) -> SnippetValidationError? {
        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return .emptyName
        }
        if keyword.isEmpty {
            return nil
        }
        if keyword.contains(where: { $0.isWhitespace || $0.isNewline }) {
            return .keywordHasWhitespace
        }
        if keyword.count > Self.maxKeywordLength {
            return .keywordTooLong(maximum: Self.maxKeywordLength)
        }
        if let other = snippets.first(where: { $0.keyword == keyword && $0.id != id }) {
            return .duplicateKeyword(usedBy: other.name)
        }
        return nil
    }

    /// Adds a snippet; the caller has validated it.
    @discardableResult
    public mutating func add(name: String, keyword: String, text: String, now: TimeInterval) -> Snippet {
        let snippet = Snippet(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            keyword: keyword,
            text: text,
            created: now,
            modified: now
        )
        snippets.append(snippet)
        return snippet
    }

    /// Changes a snippet's name, keyword and text. Returns false when there is no such snippet.
    @discardableResult
    public mutating func update(id: String, name: String, keyword: String, text: String, now: TimeInterval) -> Bool {
        guard let index = snippets.firstIndex(where: { $0.id == id }) else { return false }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard snippets[index].name != trimmed || snippets[index].keyword != keyword || snippets[index].text != text
        else { return true }
        snippets[index].name = trimmed
        snippets[index].keyword = keyword
        snippets[index].text = text
        snippets[index].modified = now
        return true
    }

    @discardableResult
    public mutating func delete(id: String) -> Snippet? {
        guard let index = snippets.firstIndex(where: { $0.id == id }) else { return nil }
        return snippets.remove(at: index)
    }

    /// Returns whether the snippet is pinned now, or nil when there is no such snippet.
    @discardableResult
    public mutating func togglePin(id: String) -> Bool? {
        guard let index = snippets.firstIndex(where: { $0.id == id }) else { return nil }
        snippets[index].pinned.toggle()
        return snippets[index].pinned
    }

    /// A name not used yet: "Name", else "Name 2", "Name 3"…
    public func availableName(_ base: String) -> String {
        let names = Set(snippets.map(\.name))
        guard names.contains(base) else { return base }
        var number = 2
        while names.contains("\(base) \(number)") { number += 1 }
        return "\(base) \(number)"
    }
}
