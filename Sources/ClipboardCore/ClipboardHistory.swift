import Foundation
import SquireKit

/// Everything copied, most recently copied first. Kept in clipboard-history.json.
public struct ClipboardHistory: Codable, Equatable, Sendable {
    /// Unpinned items kept at most, whatever the retention, so the file stays small enough to
    /// rewrite on every copy.
    public static let maxUnpinnedItems = 5000

    public private(set) var items: [ClipboardItem]

    enum CodingKeys: String, CodingKey {
        case version, items
    }

    public init(items: [ClipboardItem] = []) {
        self.items = items.sorted { $0.lastCopied > $1.lastCopied }
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(items: try container.decodeIfPresent([ClipboardItem].self, forKey: .items) ?? [])
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(1, forKey: .version)
        try container.encode(items, forKey: .items)
    }

    public func item(id: String) -> ClipboardItem? {
        items.first { $0.id == id }
    }

    /// Records a copy. Content already in the history moves to the top and counts once more.
    /// A nil `source` (Squire's own copy, e.g. pasting from this history) keeps the app already
    /// recorded.
    @discardableResult
    public mutating func record(_ content: ClipboardContent, source: SourceApp?, now: TimeInterval) -> ClipboardItem {
        if let index = items.firstIndex(where: { $0.content.isSameContent(as: content) }) {
            var item = items.remove(at: index)
            item.lastCopied = now
            item.copyCount += 1
            if let source {
                item.sourceApp = source
            }
            items.insert(item, at: 0)
            return item
        }
        let item = ClipboardItem(content: content, firstCopied: now, lastCopied: now, sourceApp: source)
        items.insert(item, at: 0)
        return item
    }

    /// Pins or unpins the item. Returns whether it is pinned now, or nil when there is no such item.
    @discardableResult
    public mutating func togglePin(id: String) -> Bool? {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return nil }
        items[index].pinned.toggle()
        return items[index].pinned
    }

    @discardableResult
    public mutating func delete(id: String) -> ClipboardItem? {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return nil }
        return items.remove(at: index)
    }

    /// Deletes everything that isn't pinned. Returns what was deleted.
    @discardableResult
    public mutating func deleteAllUnpinned() -> [ClipboardItem] {
        let removed = items.filter { !$0.pinned }
        items.removeAll { !$0.pinned }
        return removed
    }

    /// Drops unpinned items last copied more than `retentionDays` ago, and the oldest unpinned ones
    /// beyond `maxUnpinnedItems`. Pinned items are kept forever. Returns what was dropped.
    @discardableResult
    public mutating func prune(retentionDays: Int, now: TimeInterval) -> [ClipboardItem] {
        let cutoff = now - Double(retentionDays) * 86_400
        var unpinnedSeen = 0
        var kept: [ClipboardItem] = []
        var removed: [ClipboardItem] = []
        for item in items {
            if item.pinned {
                kept.append(item)
                continue
            }
            unpinnedSeen += 1
            if item.lastCopied < cutoff || unpinnedSeen > Self.maxUnpinnedItems {
                removed.append(item)
            } else {
                kept.append(item)
            }
        }
        if !removed.isEmpty {
            items = kept
        }
        return removed
    }

    /// Image files still in use, so the rest can be deleted.
    public var imageFiles: Set<String> {
        Set(items.compactMap { item in
            if case .image(let image) = item.content { return image.file }
            return nil
        })
    }

    /// The text copied `offset` text copies ago (0 = the latest), for snippets' `{clipboard offset=N}`.
    public func text(offset: Int) -> String? {
        guard offset >= 0 else { return nil }
        var remaining = offset
        for item in items {
            guard let text = item.content.text else { continue }
            if remaining == 0 { return text }
            remaining -= 1
        }
        return nil
    }
}
