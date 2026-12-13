import Foundation
import SquireKit

/// The `snippets` section of config.json. Every key is optional.
public struct SnippetSettings: Decodable, Equatable, Sendable {
    public static let section = "snippets"

    /// Whether typing a snippet's keyword in any app replaces it with the snippet.
    public var autoExpand: Bool

    public static let defaults = SnippetSettings(autoExpand: true)

    public init(autoExpand: Bool) {
        self.autoExpand = autoExpand
    }

    public enum CodingKeys: String, CodingKey, CaseIterable {
        case autoExpand = "auto-expand"
    }

    public init(from decoder: Decoder) throws {
        try decoder.rejectUnknownKeys(CodingKeys.self)
        let container = try decoder.container(keyedBy: CodingKeys.self)
        autoExpand = try container.decodeIfPresent(Bool.self, forKey: .autoExpand) ?? Self.defaults.autoExpand
    }
}
