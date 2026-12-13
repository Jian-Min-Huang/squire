import Foundation

/// Text folding shared by every search in Squire, so "Café", "cafe" and "ｃａｆｅ" match alike.
public enum TextNormalizer {
    /// Lower case, without diacritics, with full-width Latin letters and digits made half-width.
    public static func normalize(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }

    /// The words of a query, normalized. Empty when the query is blank.
    public static func queryTokens(_ query: String) -> [String] {
        normalize(query)
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
    }

    /// Whether every token occurs somewhere in `haystack` (already normalized).
    public static func containsAll(_ tokens: [String], in haystack: String) -> Bool {
        tokens.allSatisfy { haystack.contains($0) }
    }
}
