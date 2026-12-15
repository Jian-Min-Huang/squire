import Foundation
import SquireKit

/// The user's own data that search takes into account. Keys are base emoji (no skin tone).
public struct EmojiSearchContext: Sendable {
    public var customKeywords: [String: [String]]
    /// Pinned emoji, in the order the user arranged them.
    public var pinned: [String]
    /// Frecency dates, see `Frecency`.
    public var frecency: [String: TimeInterval]

    public init(
        customKeywords: [String: [String]] = [:],
        pinned: [String] = [],
        frecency: [String: TimeInterval] = [:]
    ) {
        self.customKeywords = customKeywords
        self.pinned = pinned
        self.frecency = frecency
    }

    /// What search sees of the user's data: pins and keywords from `EmojiUserData`, ranking
    /// from `EmojiUsage`.
    public init(userData: EmojiUserData, usage: EmojiUsage) {
        self.init(customKeywords: userData.customKeywords, pinned: userData.pinned, frecency: usage.frecency)
    }

    public static let empty = EmojiSearchContext()
}

/// Finds emoji by English or Traditional Chinese name, tag, shortcode, category or custom keyword.
///
/// Every word of the query must match something. Each word scores by the kind of match, wherever
/// it falls in the name: a whole name beats a whole word ("heart" in "red heart"), which beats a
/// word prefix, then tags, then substrings. Results with the same score fall back to pin order,
/// then frecency, then the shorter (more basic) name, then catalog order — so "heart" lists ❤️
/// "red heart" before 💘 "heart with arrow".
///
/// Other Symbols mostly carry raw Unicode names ("right tack", "smile"), so they would crowd out
/// emoji. Strong matches (every word matched at least a tag exactly) come before weak ones
/// (prefixes, substrings, category), and within each, emoji come before symbols the user hasn't
/// pinned, used or given keywords. So "smile" lists the smileys before ⌣, but "enter" still puts ⏎
/// ahead of 📻 (which only matches the start of "entertainment").
public struct EmojiSearch: Sendable {
    public let catalog: EmojiCatalog
    private let index: [IndexedEmoji]

    private struct IndexedEmoji: Sendable {
        let names: [String]
        /// Words of both names. Chinese names split only at punctuation ("旗子：台灣" → 旗子, 台灣).
        let nameWords: [String]
        let tags: [String]
        let shortcodes: [String]
        let categoryTerms: [String]
        /// Length of the English name, the tie-breaker that puts basic emoji first.
        let nameLength: Int
    }

    private enum Points {
        static let nameExact = 100
        static let customExact = 95
        static let customPrefix = 85
        static let nameWordExact = 80
        static let shortcodeExact = 78
        static let nameWordPrefix = 75
        static let shortcodePrefix = 70
        static let tagExact = 65
        static let tagPrefix = 55
        static let nameContains = 45
        static let tagContains = 35
        static let customContains = 35
        static let categoryPrefix = 20
        /// A Chinese word inside a Chinese name, below a name that starts with it.
        static let chineseNameContains = 65
        /// The lowest score per word of a strong match: an exact tag.
        static let strongMatch = tagExact
        /// Added once when a multi-word query equals a name, e.g. "thumbs up".
        static let fullNameExactBonus = 100
        static let fullNamePrefixBonus = 50
    }

    /// The words of a query: normalized, with shortcode colons (`:thumbsup:`) removed.
    public static func queryTokens(_ query: String) -> [String] {
        TextNormalizer.queryTokens(query)
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ":")) }
            .filter { !$0.isEmpty }
    }

    public init(catalog: EmojiCatalog) {
        self.catalog = catalog
        self.index = catalog.emojis.map { emoji in
            let english = TextNormalizer.normalize(emoji.name)
            let chinese = TextNormalizer.normalize(emoji.nameZh)
            let names = [english, chinese].filter { !$0.isEmpty }
            return IndexedEmoji(
                names: names,
                nameWords: names.flatMap { $0.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init) },
                tags: (emoji.tags + emoji.tagsZh).map(TextNormalizer.normalize),
                shortcodes: emoji.shortcodes.map(TextNormalizer.normalize),
                categoryTerms: emoji.category.searchTerms.map(TextNormalizer.normalize),
                nameLength: english.count
            )
        }
    }

    /// Matches for `query`, best first, optionally limited to one category.
    /// An empty query returns the whole catalog (or category) in catalog order.
    public func search(_ query: String, category: EmojiCategory? = nil, context: EmojiSearchContext = .empty) -> [Emoji] {
        let tokens = Self.queryTokens(query)
        let emojis = catalog.emojis
        guard !tokens.isEmpty else {
            return category.map { wanted in emojis.filter { $0.category == wanted } } ?? emojis
        }
        let fullQuery = tokens.joined(separator: " ")
        // A leading colon (":joy") means the user is typing a shortcode, so an exact one wins outright.
        let isShortcodeQuery = query.trimmingCharacters(in: .whitespaces).hasPrefix(":")
        let customByEmoji = context.customKeywords.mapValues { $0.map(TextNormalizer.normalize) }
        // Chinese doesn't put spaces between words, so a Chinese word inside a name ("箭頭" in
        // "向上箭頭") counts as a strong match, though below a name that starts with it.
        let isChinese = tokens.map { token in token.unicodeScalars.contains { $0.properties.isIdeographic } }
        let pinRank = Dictionary(context.pinned.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })

        var matches: [(position: Int, score: Int, isStrong: Bool, isDemoted: Bool)] = []
        for (position, emoji) in emojis.enumerated() {
            if let category, emoji.category != category { continue }
            let entry = index[position]
            let custom = customByEmoji[emoji.emoji] ?? []

            var total = 0
            var matchedAll = true
            var isStrong = true
            for (number, token) in tokens.enumerated() {
                let points = Self.score(
                    token: token, isChinese: isChinese[number], entry: entry, custom: custom,
                    isShortcodeQuery: isShortcodeQuery
                )
                guard points > 0 else { matchedAll = false; break }
                total += points
                isStrong = isStrong && points >= Points.strongMatch
            }
            guard matchedAll else { continue }

            if tokens.count > 1 {
                if entry.names.contains(fullQuery) {
                    total += Points.fullNameExactBonus
                } else if entry.names.contains(where: { $0.hasPrefix(fullQuery) }) {
                    total += Points.fullNamePrefixBonus
                }
            }
            let isDemoted = emoji.isSymbol && custom.isEmpty
                && context.frecency[emoji.emoji] == nil && pinRank[emoji.emoji] == nil
            matches.append((position, total, isStrong, isDemoted))
        }

        matches.sort { a, b in
            if a.isStrong != b.isStrong { return a.isStrong }
            if a.isDemoted != b.isDemoted { return b.isDemoted }
            if a.score != b.score { return a.score > b.score }
            let emojiA = emojis[a.position].emoji
            let emojiB = emojis[b.position].emoji
            let pinA = pinRank[emojiA] ?? Int.max
            let pinB = pinRank[emojiB] ?? Int.max
            if pinA != pinB { return pinA < pinB }
            let usedA = context.frecency[emojiA] ?? -.infinity
            let usedB = context.frecency[emojiB] ?? -.infinity
            if usedA != usedB { return usedA > usedB }
            let lengthA = index[a.position].nameLength
            let lengthB = index[b.position].nameLength
            if lengthA != lengthB { return lengthA < lengthB }
            return a.position < b.position
        }
        return matches.map { emojis[$0.position] }
    }

    private static func score(
        token: String, isChinese: Bool, entry: IndexedEmoji, custom: [String], isShortcodeQuery: Bool
    ) -> Int {
        var best = 0
        func consider(_ points: Int) { best = max(best, points) }

        for name in entry.names {
            if name == token { return Points.nameExact }
            if name.hasPrefix(token) { consider(Points.nameWordPrefix) }
            else if name.contains(token) { consider(isChinese ? Points.chineseNameContains : Points.nameContains) }
        }
        for keyword in custom {
            if keyword == token { consider(Points.customExact) }
            else if keyword.hasPrefix(token) { consider(Points.customPrefix) }
            else if keyword.contains(token) { consider(Points.customContains) }
        }
        for word in entry.nameWords where word.hasPrefix(token) {
            consider(word == token ? Points.nameWordExact : Points.nameWordPrefix)
        }
        for code in entry.shortcodes where code.hasPrefix(token) {
            if code == token {
                if isShortcodeQuery { return Points.nameExact }
                consider(Points.shortcodeExact)
            } else {
                consider(Points.shortcodePrefix)
            }
        }
        for tag in entry.tags {
            if tag == token { consider(Points.tagExact) }
            else if tag.hasPrefix(token) { consider(Points.tagPrefix) }
            else if tag.contains(token) { consider(Points.tagContains) }
        }
        if best == 0, entry.categoryTerms.contains(where: { $0.hasPrefix(token) }) {
            consider(Points.categoryPrefix)
        }
        return best
    }
}
