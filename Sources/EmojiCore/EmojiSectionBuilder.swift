import Foundation

/// One titled block of the picker grid.
public struct EmojiSection: Sendable {
    public let id: String
    public let title: String
    public let emojis: [Emoji]

    public init(id: String, title: String, emojis: [Emoji]) {
        self.id = id
        self.title = title
        self.emojis = emojis
    }
}

/// The choices of the picker's category menu.
public enum EmojiFilter: Hashable, Sendable {
    case all
    case pinned
    case frequentlyUsed
    case category(EmojiCategory)

    public var title: String {
        switch self {
        case .all:                  return "All Categories"
        case .pinned:               return "Pinned"
        case .frequentlyUsed:       return "Frequently Used"
        case .category(let value):  return value.title
        }
    }

    /// Menu order: everything, the user's own lists, then the categories.
    public static let allFilters: [EmojiFilter] =
        [.all, .pinned, .frequentlyUsed] + EmojiCategory.allCases.map { .category($0) }
}

public enum EmojiSectionBuilder {
    public static let pinnedID = "pinned"
    public static let frequentlyUsedID = "frequently-used"
    public static let resultsID = "results"

    /// What the grid shows.
    ///
    /// With no query, as in Raycast: Pinned (in the user's order), Frequently Used (up to two
    /// full rows), then one section per category. Choosing a filter shows just that
    /// list; Frequently Used then lists every emoji used so far. Empty lists are left out.
    ///
    /// With a query: a single "Results" section, best first, limited to the filter, or nothing when
    /// no emoji matches.
    public static func sections(
        for query: String,
        filter: EmojiFilter = .all,
        engine: EmojiSearch,
        context: EmojiSearchContext = .empty
    ) -> [EmojiSection] {
        let catalog = engine.catalog
        guard !EmojiSearch.queryTokens(query).isEmpty else {
            var sections: [EmojiSection] = []
            if filter == .all || filter == .pinned {
                sections.append(EmojiSection(id: pinnedID, title: EmojiFilter.pinned.title, emojis: pinned(in: catalog, context)))
            }
            if filter == .all || filter == .frequentlyUsed {
                let used = frequentlyUsed(in: catalog, context)
                let shown = filter == .all ? Array(used.prefix(GridNavigation.columns * 2)) : used
                sections.append(EmojiSection(id: frequentlyUsedID, title: EmojiFilter.frequentlyUsed.title, emojis: shown))
            }
            var byCategory: [EmojiCategory: [Emoji]] = [:]
            for emoji in catalog.emojis {
                byCategory[emoji.category, default: []].append(emoji)
            }
            for category in EmojiCategory.allCases where filter == .all || filter == .category(category) {
                sections.append(EmojiSection(id: category.rawValue, title: category.title, emojis: byCategory[category] ?? []))
            }
            return sections.filter { !$0.emojis.isEmpty }
        }

        var results: [Emoji]
        switch filter {
        case .all:
            results = engine.search(query, context: context)
        case .category(let category):
            results = engine.search(query, category: category, context: context)
        case .pinned:
            let pinned = Set(context.pinned)
            results = engine.search(query, context: context).filter { pinned.contains($0.emoji) }
        case .frequentlyUsed:
            results = engine.search(query, context: context).filter { context.frecency[$0.emoji] != nil }
        }
        return results.isEmpty ? [] : [EmojiSection(id: resultsID, title: "Results", emojis: results)]
    }

    /// Pinned emoji in the user's order, skipping any this Mac can't show.
    private static func pinned(in catalog: EmojiCatalog, _ context: EmojiSearchContext) -> [Emoji] {
        var seen: Set<String> = []
        return context.pinned
            .compactMap { catalog.entry(for: $0) }
            .filter { seen.insert($0.emoji).inserted }
    }

    /// Every emoji used so far, most used first.
    private static func frequentlyUsed(in catalog: EmojiCatalog, _ context: EmojiSearchContext) -> [Emoji] {
        var seen: Set<String> = []
        return context.frecency
            .sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
            .compactMap { catalog.entry(for: $0.key) }
            .filter { seen.insert($0.emoji).inserted }
    }
}
