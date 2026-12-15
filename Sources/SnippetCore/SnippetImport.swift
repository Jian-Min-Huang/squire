import Foundation

/// A snippet read from another app's file, before it joins the library.
public struct ImportedSnippet: Equatable, Sendable {
    public var name: String
    public var keyword: String
    public var text: String

    public init(name: String, keyword: String, text: String) {
        self.name = name
        self.keyword = keyword
        self.text = text
    }
}

public struct ImportSummary: Equatable, Sendable {
    public var added = 0
    /// Already in the library with the same name and text.
    public var duplicates = 0
    /// Added without their keyword, because it was taken or isn't a valid keyword.
    public var keywordsDropped: [String] = []

    public init() {}

    public var description: String {
        var parts = ["Imported \(added) snippet\(added == 1 ? "" : "s")."]
        if duplicates > 0 {
            parts.append("Skipped \(duplicates) already in Squire.")
        }
        if !keywordsDropped.isEmpty {
            parts.append("Left out keywords already in use or not valid: \(keywordsDropped.joined(separator: " ")).")
        }
        return parts.joined(separator: " ")
    }
}

public struct SnippetImportError: LocalizedError, Equatable {
    public let message: String
    public var errorDescription: String? { message }
}

/// Reads snippets exported from Raycast (or Squire's own file), and writes them in Raycast's format.
public enum SnippetImport {
    /// Raycast's export (`[{"name", "text", "keyword"}]`, which `exportJSON` also writes) or a
    /// snippets.json from Squire.
    public static func parseJSON(_ data: Data) throws -> [ImportedSnippet] {
        struct RaycastSnippet: Decodable {
            let name: String
            let text: String
            let keyword: String?
        }
        if let array = try? JSONDecoder().decode([RaycastSnippet].self, from: data) {
            return array.map { ImportedSnippet(name: $0.name, keyword: $0.keyword ?? "", text: $0.text) }
        }
        if let library = try? JSONDecoder().decode(SnippetLibrary.self, from: data), !library.snippets.isEmpty {
            return library.snippets.map { ImportedSnippet(name: $0.name, keyword: $0.keyword, text: $0.text) }
        }
        throw SnippetImportError(message: "This isn't a snippets file from Raycast or Squire: expected a list of snippets, each with a \"name\" and a \"text\".")
    }

    /// Writes snippets the way Raycast exports them, so Raycast (and Squire) can import them.
    public static func exportJSON(_ snippets: [Snippet]) throws -> Data {
        struct RaycastSnippet: Encodable {
            let name: String
            let text: String
            let keyword: String?
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(snippets.map {
            RaycastSnippet(name: $0.name, text: $0.text, keyword: $0.keyword.isEmpty ? nil : $0.keyword)
        })
    }
}

extension SnippetLibrary {
    /// Adds imported snippets, skipping ones already here (same name and text). A keyword that is
    /// taken or invalid is left out rather than losing the snippet.
    @discardableResult
    public mutating func importSnippets(_ imported: [ImportedSnippet], now: TimeInterval) -> ImportSummary {
        var summary = ImportSummary()
        for item in imported {
            let name = item.name.trimmingCharacters(in: .whitespacesAndNewlines)
            if snippets.contains(where: { $0.name == name && $0.text == item.text }) {
                summary.duplicates += 1
                continue
            }
            var keyword = item.keyword
            if !keyword.isEmpty, validate(name: name.isEmpty ? "x" : name, keyword: keyword) != nil {
                summary.keywordsDropped.append(keyword)
                keyword = ""
            }
            add(name: name.isEmpty ? availableName("Imported Snippet") : name, keyword: keyword, text: item.text, now: now)
            summary.added += 1
        }
        return summary
    }
}
