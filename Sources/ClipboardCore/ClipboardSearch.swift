import Foundation
import SquireKit

/// What a clipboard list shows: everything, pinned items, or one kind.
public enum ClipboardFilter: Equatable, Sendable {
    case all
    case pinned
    case kind(ClipboardKind)
}

/// Finds history items by their text or file paths. Every query word must occur (case, accents
/// and width ignored); order stays most recently copied first, as in a clipboard viewer.
///
/// Normalized text is cached per item, since an item's content never changes.
public final class ClipboardSearchIndex {
    /// Long texts are searched in their first part only.
    public static let searchedPrefix = 100_000

    private var cache: [String: String] = [:]

    public init() {}

    /// Items passing `filter` whose text contains every word of `query`.
    public func search(_ query: String, filter: ClipboardFilter, in items: [ClipboardItem]) -> [ClipboardItem] {
        let tokens = TextNormalizer.queryTokens(query)
        return items.filter { item in
            switch filter {
            case .all: break
            case .pinned: guard item.pinned else { return false }
            case .kind(let kind): guard item.kind == kind else { return false }
            }
            return tokens.isEmpty || TextNormalizer.containsAll(tokens, in: searchableText(item))
        }
    }

    /// Forgets items that are gone.
    public func retain(ids: Set<String>) {
        cache = cache.filter { ids.contains($0.key) }
    }

    private func searchableText(_ item: ClipboardItem) -> String {
        if let cached = cache[item.id] { return cached }
        let text: String
        switch item.content {
        case .text(let value): text = TextNormalizer.normalize(String(value.prefix(Self.searchedPrefix)))
        case .files(let paths): text = TextNormalizer.normalize(paths.joined(separator: "\n"))
        case .image:           text = ""
        }
        cache[item.id] = text
        return text
    }
}
