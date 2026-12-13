import Foundation

/// A value kept in a JSON file that the app writes: loaded at start, saved shortly after every
/// change, and re-read when something else (a hand edit, Dropbox) changed the file.
///
/// If the file exists but can't be read, changes stay in memory and the file is never written, so
/// a broken hand edit isn't overwritten; `problem` says why. A symlinked file is written through
/// the link, so it can live in a synced folder.
@MainActor
public final class JSONFileStore<Value: Codable & Equatable & Sendable> {
    public let path: String
    public private(set) var value: Value
    /// Why the file can't be read or written, for the status line. Nil when all is well.
    public private(set) var problem: String?
    /// Called when a problem appears or goes away (nil).
    public var onProblemChange: ((String?) -> Void)?

    private let fileName: String
    private let isPrivate: Bool
    private let saveDelay: Duration
    private var isWritable = true
    private var isSaveScheduled = false
    /// The file's modification date when it was last read or written by this store.
    private var knownModification: Date?

    /// `isPrivate` makes the file 0600 in a 0700 directory, for data like clipboard history.
    public init(path: String, default defaultValue: Value, isPrivate: Bool = false, saveDelay: Duration = .milliseconds(300)) {
        self.path = path
        self.fileName = (path as NSString).lastPathComponent
        self.isPrivate = isPrivate
        self.saveDelay = saveDelay
        self.value = defaultValue
        if FileManager.default.fileExists(atPath: path) {
            load()
        }
    }

    /// Applies `change` and schedules a save if anything changed. Returns what `change` returns.
    @discardableResult
    public func update<T>(_ change: (inout Value) -> T) -> T {
        var copy = value
        let result = change(&copy)
        if copy != value {
            value = copy
            scheduleSave()
        }
        return result
    }

    /// Re-reads the file if it changed on disk since this store last read or wrote it, unless a
    /// save of ours is pending. Returns whether `value` changed.
    @discardableResult
    public func reloadIfChangedOnDisk() -> Bool {
        guard !isSaveScheduled, let modification = Self.modificationDate(path),
              modification != knownModification else { return false }
        let before = value
        load()
        return value != before
    }

    /// Writes a pending change now, e.g. before quitting.
    public func flush() {
        guard isSaveScheduled else { return }
        save()
    }

    private func load() {
        do {
            let data = try Data(contentsOf: URL(fileURLWithPath: path))
            value = try JSONDecoder().decode(Value.self, from: data)
            knownModification = Self.modificationDate(path)
            isWritable = true
            setProblem(nil)
        } catch {
            knownModification = Self.modificationDate(path)
            isWritable = false
            let reason = (error as? DecodingError).map { ConfigError($0, file: fileName).message } ?? error.localizedDescription
            setProblem("\(fileName) can't be read, so changes aren't saved until it is fixed: \(reason)")
        }
    }

    private func scheduleSave() {
        guard !isSaveScheduled else { return }
        isSaveScheduled = true
        Task { @MainActor [weak self, saveDelay] in
            try? await Task.sleep(for: saveDelay)
            self?.save()
        }
    }

    private func save() {
        guard isSaveScheduled else { return }
        isSaveScheduled = false
        guard isWritable else { return }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        do {
            let data = try encoder.encode(value)
            // Write through a symlink instead of replacing it with a plain file.
            let target = URL(fileURLWithPath: path).resolvingSymlinksInPath()
            try Paths.ensureDirectory(target.deletingLastPathComponent().path, isPrivate: isPrivate)
            try data.write(to: target, options: .atomic)
            if isPrivate {
                try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: target.path)
            }
            knownModification = Self.modificationDate(path)
            setProblem(nil)
        } catch {
            setProblem("can't save \(fileName): \(error.localizedDescription)")
        }
    }

    private func setProblem(_ message: String?) {
        guard message != problem else { return }
        problem = message
        onProblemChange?(message)
    }

    private static func modificationDate(_ path: String) -> Date? {
        let resolved = URL(fileURLWithPath: path).resolvingSymlinksInPath().path
        return (try? FileManager.default.attributesOfItem(atPath: resolved))?[.modificationDate] as? Date
    }
}
