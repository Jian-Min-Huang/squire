import Foundation

/// The last characters typed in any app, for spotting snippet keywords. The app feeds it key
/// presses and resets it whenever the caret may have moved (clicks, arrows, app switches).
public struct KeywordBuffer: Equatable, Sendable {
    public let capacity: Int
    public private(set) var text = ""

    /// One more than the longest keyword, so the character before it can be checked.
    public init(capacity: Int = SnippetLibrary.maxKeywordLength + 1) {
        self.capacity = capacity
    }

    public mutating func append(_ typed: String) {
        text += typed
        if text.count > capacity {
            text = String(text.suffix(capacity))
        }
    }

    public mutating func deleteBackward() {
        if !text.isEmpty {
            text.removeLast()
        }
    }

    public mutating func reset() {
        text = ""
    }
}

public enum KeywordMatcher {
    /// The keyword `typed` ends with, the longest when several do, or nil.
    ///
    /// A keyword that starts with a letter or digit only fires at the start of a word, so `addr`
    /// doesn't expand inside `mailaddr`. One that starts with a symbol (`;addr`, `!sig`) fires
    /// anywhere, as is usual for snippet keywords.
    public static func match(_ typed: String, keywords: [String]) -> String? {
        var best: String?
        for keyword in keywords where !keyword.isEmpty && typed.hasSuffix(keyword) {
            if let current = best, current.count >= keyword.count { continue }
            if let first = keyword.first, first.isLetter || first.isNumber {
                let before = typed.dropLast(keyword.count).last
                if let before, before.isLetter || before.isNumber { continue }
            }
            best = keyword
        }
        return best
    }
}
