import Foundation
import SquireKit

/// What the user has taught the picker: pins and custom keywords. Keys are base emoji (no skin
/// tone), so 👍🏽 and 👍 share one pin and one keyword list.
///
/// Kept in ~/.config/squire, where it can be synced. How often each emoji is used is in
/// `EmojiUsage`, kept apart so syncing doesn't churn on every paste (as snippets do).
public struct EmojiUserData: Codable, Equatable, Sendable {
    /// Pinned emoji, in the order the user arranged them.
    public var pinned: [String]
    public var customKeywords: [String: [String]]

    enum CodingKeys: String, CodingKey {
        case pinned
        case customKeywords = "custom-keywords"
    }

    public init(pinned: [String] = [], customKeywords: [String: [String]] = [:]) {
        self.pinned = pinned
        self.customKeywords = customKeywords
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        pinned = try container.decodeIfPresent([String].self, forKey: .pinned) ?? []
        customKeywords = try container.decodeIfPresent([String: [String]].self, forKey: .customKeywords) ?? [:]
    }

    public var isEmpty: Bool {
        pinned.isEmpty && customKeywords.isEmpty
    }

    public func isPinned(_ emoji: String) -> Bool {
        pinned.contains(emoji)
    }

    /// Pins `emoji` after the others, or unpins it. Returns whether it is pinned now.
    @discardableResult
    public mutating func togglePin(_ emoji: String) -> Bool {
        if let index = pinned.firstIndex(of: emoji) {
            pinned.remove(at: index)
            return false
        }
        pinned.append(emoji)
        return true
    }

    /// Whether the pinned `emoji` can move `offset` places (−1 is towards the front).
    public func canMovePin(_ emoji: String, by offset: Int) -> Bool {
        guard let index = pinned.firstIndex(of: emoji) else { return false }
        return pinned.indices.contains(index + offset)
    }

    /// Moves the pinned `emoji` `offset` places (−1 is towards the front). Returns false, changing
    /// nothing, when it isn't pinned or there is no room.
    @discardableResult
    public mutating func movePin(_ emoji: String, by offset: Int) -> Bool {
        guard canMovePin(emoji, by: offset), let index = pinned.firstIndex(of: emoji) else { return false }
        pinned.insert(pinned.remove(at: index), at: index + offset)
        return true
    }

    /// Replaces the custom keywords of `emoji`; an empty list removes them.
    public mutating func setKeywords(_ keywords: [String], for emoji: String) {
        customKeywords[emoji] = keywords.isEmpty ? nil : keywords
    }

    /// Splits what the user typed into keywords. Commas (also "，" and "、") and new lines separate
    /// them; blanks and repeats (ignoring case and width) are dropped.
    public static func keywords(from text: String) -> [String] {
        var seen: Set<String> = []
        return text.split(whereSeparator: { ",，、\n".contains($0) })
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert(TextNormalizer.normalize($0)).inserted }
    }
}

/// How often and how recently each emoji was used, by base emoji, as `Frecency` dates. Kept in
/// Application Support, apart from `EmojiUserData`.
public struct EmojiUsage: Codable, Equatable, Sendable {
    public var frecency: [String: TimeInterval]

    enum CodingKeys: String, CodingKey {
        case frecency
    }

    public init(frecency: [String: TimeInterval] = [:]) {
        self.frecency = frecency
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        frecency = try container.decodeIfPresent([String: TimeInterval].self, forKey: .frecency) ?? [:]
    }

    /// Counts one use of `emoji` at `now`.
    public mutating func uprank(_ emoji: String, now: TimeInterval) {
        frecency[emoji] = Frecency.uprank(frecency[emoji], now: now)
    }

    /// Forgets how often `emoji` was used. Returns false when there was nothing to forget.
    @discardableResult
    public mutating func resetRanking(_ emoji: String) -> Bool {
        frecency.removeValue(forKey: emoji) != nil
    }
}

/// The standalone EmojiPicker app kept pins, ranking and keywords together in
/// `~/.config/emoji-picker/user-data.json`. Squire reads it once, the first time it has no emoji
/// data of its own, and leaves the file where it is.
public enum EmojiPickerImport {
    public static let legacyPath =
        "\(FileManager.default.homeDirectoryForCurrentUser.path)/.config/emoji-picker/user-data.json"

    private struct LegacyFile: Decodable {
        let pinned: [String]?
        let frecency: [String: TimeInterval]?
        let customKeywords: [String: [String]]?

        enum CodingKeys: String, CodingKey {
            case pinned
            case frecency
            case customKeywords = "custom-keywords"
        }
    }

    /// Splits EmojiPicker's user-data.json into Squire's two files' contents.
    public static func parse(_ data: Data) throws -> (userData: EmojiUserData, usage: EmojiUsage) {
        let file: LegacyFile
        do {
            file = try JSONDecoder().decode(LegacyFile.self, from: data)
        } catch let error as DecodingError {
            throw ConfigError(error, file: "user-data.json")
        }
        return (
            EmojiUserData(pinned: file.pinned ?? [], customKeywords: file.customKeywords ?? [:]),
            EmojiUsage(frecency: file.frecency ?? [:])
        )
    }
}
