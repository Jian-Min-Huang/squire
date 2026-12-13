import Foundation
import SquireKit

/// How often and how recently each snippet was used, by snippet id. Kept apart from snippets.json
/// (in Application Support) so syncing snippets between Macs doesn't churn on every use.
public struct SnippetUsage: Codable, Equatable, Sendable {
    public var frecency: [String: TimeInterval]
    public var useCount: [String: Int]
    public var lastUsed: [String: TimeInterval]

    enum CodingKeys: String, CodingKey {
        case frecency
        case useCount = "use-count"
        case lastUsed = "last-used"
    }

    public init(frecency: [String: TimeInterval] = [:], useCount: [String: Int] = [:], lastUsed: [String: TimeInterval] = [:]) {
        self.frecency = frecency
        self.useCount = useCount
        self.lastUsed = lastUsed
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        frecency = try container.decodeIfPresent([String: TimeInterval].self, forKey: .frecency) ?? [:]
        useCount = try container.decodeIfPresent([String: Int].self, forKey: .useCount) ?? [:]
        lastUsed = try container.decodeIfPresent([String: TimeInterval].self, forKey: .lastUsed) ?? [:]
    }

    public mutating func recordUse(of id: String, now: TimeInterval) {
        frecency[id] = Frecency.uprank(frecency[id], now: now)
        useCount[id, default: 0] += 1
        lastUsed[id] = now
    }

    public mutating func forget(_ id: String) {
        frecency[id] = nil
        useCount[id] = nil
        lastUsed[id] = nil
    }

    /// Drops entries for snippets that no longer exist.
    public mutating func retain(ids: Set<String>) {
        frecency = frecency.filter { ids.contains($0.key) }
        useCount = useCount.filter { ids.contains($0.key) }
        lastUsed = lastUsed.filter { ids.contains($0.key) }
    }
}
