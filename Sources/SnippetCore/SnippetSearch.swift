import Foundation
import SquireKit

/// Finds snippets by keyword, name or text.
///
/// Every query word must match somewhere. Each scores by where it matched: the keyword exactly
/// beats the whole name, which beats the start of the name or of a word in it, then the start of
/// the keyword, then anywhere in the name, then anywhere in the text. Ties go to pinned snippets,
/// then the more used (frecency), then the name.
public enum SnippetSearch {
    private enum Points {
        static let keywordExact = 100
        static let nameExact = 95
        static let namePrefix = 80
        static let nameWordPrefix = 70
        static let keywordPrefix = 65
        static let nameContains = 50
        static let keywordContains = 40
        static let textContains = 20
    }

    /// An empty query lists every snippet: pinned first, then most used, then by name.
    public static func search(_ query: String, in snippets: [Snippet], usage: SnippetUsage) -> [Snippet] {
        let tokens = TextNormalizer.queryTokens(query)
        var scored: [(snippet: Snippet, score: Int)] = []
        for snippet in snippets {
            if tokens.isEmpty {
                scored.append((snippet, 0))
                continue
            }
            let name = TextNormalizer.normalize(snippet.name)
            let keyword = TextNormalizer.normalize(snippet.keyword)
            let words = name.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
            var text: String?
            var total = 0
            for token in tokens {
                var best = 0
                if !keyword.isEmpty {
                    if keyword == token { best = Points.keywordExact }
                    else if keyword.hasPrefix(token) { best = max(best, Points.keywordPrefix) }
                    else if keyword.contains(token) { best = max(best, Points.keywordContains) }
                }
                if name == token { best = max(best, Points.nameExact) }
                else if name.hasPrefix(token) { best = max(best, Points.namePrefix) }
                else if words.contains(where: { $0.hasPrefix(token) }) { best = max(best, Points.nameWordPrefix) }
                else if name.contains(token) { best = max(best, Points.nameContains) }
                if best == 0 {
                    if text == nil { text = TextNormalizer.normalize(snippet.text) }
                    if text?.contains(token) == true { best = Points.textContains }
                }
                guard best > 0 else { total = 0; break }
                total += best
            }
            if total > 0 {
                scored.append((snippet, total))
            }
        }
        scored.sort { a, b in
            if a.score != b.score { return a.score > b.score }
            if a.snippet.pinned != b.snippet.pinned { return a.snippet.pinned }
            let usedA = usage.frecency[a.snippet.id] ?? -.infinity
            let usedB = usage.frecency[b.snippet.id] ?? -.infinity
            if usedA != usedB { return usedA > usedB }
            return a.snippet.name.localizedStandardCompare(b.snippet.name) == .orderedAscending
        }
        return scored.map(\.snippet)
    }
}
