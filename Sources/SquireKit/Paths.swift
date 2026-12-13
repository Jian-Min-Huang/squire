import Foundation

/// Where Squire keeps its files. Features name their own files inside these two directories.
public enum Paths {
    private static let home = FileManager.default.homeDirectoryForCurrentUser.path

    /// `~/.config/squire`: what the user writes or may want to sync between Macs (config.json,
    /// snippets.json) and error.log.
    public static let configDirectory = "\(home)/.config/squire"

    /// `~/.config/squire/config.json`.
    public static let configFile = "\(configDirectory)/config.json"

    /// `~/Library/Application Support/Squire`: what Squire records on its own and nobody should
    /// sync with their dotfiles, above all the clipboard history. Created owner-only (0700).
    public static let dataDirectory = "\(home)/Library/Application Support/Squire"

    /// Creates `directory` (and its parents) if needed, owner-only when `isPrivate`.
    public static func ensureDirectory(_ directory: String, isPrivate: Bool = false) throws {
        let fm = FileManager.default
        var isDirectory: ObjCBool = false
        if fm.fileExists(atPath: directory, isDirectory: &isDirectory), isDirectory.boolValue {
            return
        }
        let attributes: [FileAttributeKey: Any]? = isPrivate ? [.posixPermissions: 0o700] : nil
        try fm.createDirectory(atPath: directory, withIntermediateDirectories: true, attributes: attributes)
    }
}
