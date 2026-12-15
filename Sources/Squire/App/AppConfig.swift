import Foundation
import ClipboardCore
import SnippetCore
import SquireKit

/// config.json: one section per feature, named by the feature's id. Every key is optional;
/// unknown keys and bad values throw a `ConfigError` naming the key path, so a config that
/// parses is safe to apply.
struct AppConfig: Decodable, Equatable {
    var clipboard: ClipboardSettings
    var snippets: SnippetSettings

    static let defaults = AppConfig(clipboard: .defaults, snippets: .defaults)

    init(clipboard: ClipboardSettings, snippets: SnippetSettings) {
        self.clipboard = clipboard
        self.snippets = snippets
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case clipboard = "clipboard"
        case snippets = "snippets"
    }

    init(from decoder: Decoder) throws {
        try decoder.rejectUnknownKeys(CodingKeys.self)
        let container = try decoder.container(keyedBy: CodingKeys.self)
        clipboard = try container.decodeIfPresent(ClipboardSettings.self, forKey: .clipboard) ?? .defaults
        snippets = try container.decodeIfPresent(SnippetSettings.self, forKey: .snippets) ?? .defaults
    }

    static var path: String { Paths.configFile }

    static let defaultContent = """
    {
        "clipboard": {
            "retention-days": \(ClipboardSettings.defaults.retentionDays),
            "ignored-apps": \(JSONEdit.stringArray(ClipboardSettings.defaultIgnoredApps))
        },
        "snippets": {
            "auto-expand": \(SnippetSettings.defaults.autoExpand)
        }
    }

    """

    /// Creates the config directory and a default config.json if there is none yet.
    static func createDefaultIfNeeded() {
        guard !FileManager.default.fileExists(atPath: path) else { return }
        try? Paths.ensureDirectory(Paths.configDirectory)
        try? defaultContent.write(toFile: path, atomically: true, encoding: .utf8)
        print("Created default config at \(path)")
    }

    static func parse(_ data: Data) throws -> AppConfig {
        do {
            return try JSONDecoder().decode(AppConfig.self, from: data)
        } catch let error as DecodingError {
            throw ConfigError(error)
        }
    }

    /// Writes one setting from the menu bar in place, keeping the file's formatting. `value` is
    /// JSON text. Returns false when the file can't be read or isn't a JSON object.
    static func save(_ keyPath: [String], json value: String) -> Bool {
        guard let content = try? String(contentsOfFile: path, encoding: .utf8),
              let updated = JSONEdit.setting(keyPath, to: value, in: content)
        else { return false }
        do {
            // Through a symlink (dotfiles), not over it.
            let target = URL(fileURLWithPath: path).resolvingSymlinksInPath()
            try updated.write(to: target, atomically: true, encoding: .utf8)
            return true
        } catch {
            return false
        }
    }
}
