import Foundation
import ClipboardCore
import SnippetCore
import SquireKit
import VoiceCore

/// config.json: one section per feature, named by the feature's id. Every key is optional;
/// unknown keys and bad values throw a `ConfigError` naming the key path, so a config that
/// parses is safe to apply.
struct AppConfig: Decodable, Equatable {
    var clipboard: ClipboardSettings
    var snippets: SnippetSettings
    var voice: VoiceSettings

    static let defaults = AppConfig(clipboard: .defaults, snippets: .defaults, voice: .defaults)

    init(clipboard: ClipboardSettings, snippets: SnippetSettings, voice: VoiceSettings) {
        self.clipboard = clipboard
        self.snippets = snippets
        self.voice = voice
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case clipboard = "clipboard"
        case snippets = "snippets"
        case voice = "voice"
    }

    init(from decoder: Decoder) throws {
        try decoder.rejectUnknownKeys(CodingKeys.self)
        let container = try decoder.container(keyedBy: CodingKeys.self)
        clipboard = try container.decodeIfPresent(ClipboardSettings.self, forKey: .clipboard) ?? .defaults
        snippets = try container.decodeIfPresent(SnippetSettings.self, forKey: .snippets) ?? .defaults
        voice = try container.decodeIfPresent(VoiceSettings.self, forKey: .voice) ?? .defaults
    }

    static var path: String { Paths.configFile }

    private static let baseContent = """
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

    static let defaultContent = JSONEdit.appending(VoiceSettings.section, json: VoiceSettings.defaultJSON, in: baseContent) ?? baseContent

    /// Creates the config directory and a default config.json if there is none yet.
    static func createDefaultIfNeeded() {
        guard !FileManager.default.fileExists(atPath: path) else { return }
        try? Paths.ensureDirectory(Paths.configDirectory)
        try? defaultContent.write(toFile: path, atomically: true, encoding: .utf8)
        print("Created default config at \(path)")
    }

    /// The first time config.json has no `voice` section, adds PhemeMurmur's config.json as that
    /// section (its keys are the same), or the default section when there is none, so the menu
    /// has entries to mark active. PhemeMurmur's file is left where it is.
    static func addVoiceSectionIfNeeded() {
        guard let data = FileManager.default.contents(atPath: path),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              root[VoiceSettings.section] == nil
        else { return }
        let legacy = PhemeMurmurImport.legacySection()
        guard edit({ JSONEdit.appending(VoiceSettings.section, json: legacy ?? VoiceSettings.defaultJSON, in: $0) }) else {
            ErrorLog.append(context: "config", message: "can't add the voice section to \(path)")
            return
        }
        if legacy != nil {
            print("Imported PhemeMurmur's settings from \(PhemeMurmurImport.legacyPath) into the voice section of \(path)")
        }
    }

    static func parse(_ data: Data) throws -> AppConfig {
        do {
            return try JSONDecoder().decode(AppConfig.self, from: data)
        } catch let error as DecodingError {
            throw ConfigError(error)
        }
    }

    /// Writes a change from the menu bar in place: `transform` is one of `JSONEdit`'s edits, which
    /// keep the file's formatting. Returns false when the file can't be read or written, or
    /// `transform` returns nil.
    static func edit(_ transform: (String) -> String?) -> Bool {
        guard let content = try? String(contentsOfFile: path, encoding: .utf8),
              let updated = transform(content)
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
