import Foundation
import SquireKit

/// The `clipboard` section of config.json. Every key is optional.
public struct ClipboardSettings: Decodable, Equatable, Sendable {
    public static let section = "clipboard"
    public static let retentionRange = 1...3650
    /// What the menu bar offers; any number in `retentionRange` works in the file.
    public static let retentionChoices = [1, 7, 30, 90, 365]
    /// Apps whose copies are never recorded: password managers that don't mark their copies as
    /// concealed. Most do, and those are skipped anyway.
    public static let defaultIgnoredApps = [
        "com.apple.keychainaccess",
        "com.apple.Passwords",
        "com.1password.1password",
        "com.bitwarden.desktop",
    ]

    /// Days an unpinned item stays after it was last copied.
    public var retentionDays: Int
    /// Bundle identifiers.
    public var ignoredApps: [String]

    public static let defaults = ClipboardSettings(retentionDays: 30, ignoredApps: defaultIgnoredApps)

    public init(retentionDays: Int, ignoredApps: [String]) {
        self.retentionDays = retentionDays
        self.ignoredApps = ignoredApps
    }

    public enum CodingKeys: String, CodingKey, CaseIterable {
        case retentionDays = "retention-days"
        case ignoredApps = "ignored-apps"
    }

    public init(from decoder: Decoder) throws {
        try decoder.rejectUnknownKeys(CodingKeys.self)
        let container = try decoder.container(keyedBy: CodingKeys.self)
        retentionDays = try container.decodeIfPresent(Int.self, forKey: .retentionDays, in: Self.retentionRange)
            ?? Self.defaults.retentionDays
        ignoredApps = try container.decodeIfPresent([String].self, forKey: .ignoredApps) ?? Self.defaults.ignoredApps
    }

    /// "1 Day", "30 Days", "1 Year".
    public static func retentionTitle(_ days: Int) -> String {
        if days % 365 == 0 {
            let years = days / 365
            return years == 1 ? "1 Year" : "\(years) Years"
        }
        return days == 1 ? "1 Day" : "\(days) Days"
    }
}
