import AppKit
import SnippetCore
import SquireKit
import UniformTypeIdentifiers

/// Snippets: saved texts with placeholders, pasted from the Clipboard & Snippets panel or
/// expanded by typing their keyword in any app.
///
/// snippets.json lives in ~/.config/squire so it can be synced (a symlink into Dropbox works);
/// it is re-read when it changes on disk. Usage counts live in Application Support, so syncing
/// doesn't churn on every use.
@MainActor
final class SnippetFeature: Feature {
    let id = SnippetSettings.section
    let menuTitle = "Snippets"
    let menuSymbol = "text.quote"

    static let libraryPath = "\(Paths.configDirectory)/snippets.json"
    static let usagePath = "\(Paths.dataDirectory)/snippet-usage.json"

    let library: JSONFileStore<SnippetLibrary>
    let usage: JSONFileStore<SnippetUsage>
    let expander: SnippetExpander
    private(set) var settings = SnippetSettings.defaults
    private(set) lazy var listSource = SnippetListSource(feature: self)

    /// Text on the clipboard or earlier in its history, for `{clipboard}`. Set by the app.
    var clipboardText: ((Int) -> String?)?
    /// Writes `auto-expand` to config.json. Set by the app.
    var onChangeAutoExpand: ((Bool) -> Void)?

    private let problems: ProblemCenter
    private var editor: SnippetEditorController?

    init(problems: ProblemCenter, keyTap: KeyEventTap) {
        self.problems = problems
        library = JSONFileStore(path: Self.libraryPath, default: SnippetLibrary())
        usage = JSONFileStore(path: Self.usagePath, default: SnippetUsage(), isPrivate: true)
        expander = SnippetExpander(tap: keyTap)
        library.onProblemChange = { [weak problems, id] message in problems?.set(id, message) }
        usage.onProblemChange = { [weak problems, id] message in problems?.set("\(id)-usage", message) }
        if let problem = library.problem { problems.set(id, problem) }
        if let problem = usage.problem { problems.set("\(id)-usage", problem) }
    }

    func start() {
        expander.onMatch = { [weak self] keyword in self?.expand(keyword: keyword) }
        refreshKeywords()
    }

    func apply(_ settings: SnippetSettings) {
        self.settings = settings
        updateExpander()
    }

    func accessibilityGranted() {
        updateExpander()
    }

    private func updateExpander() {
        let running = expander.setEnabled(settings.autoExpand)
        if settings.autoExpand && !running && PasteService.canPaste {
            problems.set("\(id)-expansion", "can't watch typing for snippet keywords")
        } else {
            problems.set("\(id)-expansion", nil)
        }
    }

    /// Picks up edits made to snippets.json elsewhere (by hand, another Mac).
    func reloadIfChangedOnDisk() {
        if library.reloadIfChangedOnDisk() {
            refreshKeywords()
        }
    }

    /// Changes the library and keeps the keyword list in step.
    @discardableResult
    func updateLibrary<T>(_ change: (inout SnippetLibrary) -> T) -> T {
        let result = library.update(change)
        refreshKeywords()
        return result
    }

    private func refreshKeywords() {
        expander.setKeywords(Array(library.value.keywordMap.keys))
        let ids = Set(library.value.snippets.map(\.id))
        if usage.value.frecency.keys.contains(where: { !ids.contains($0) }) {
            usage.update { $0.retain(ids: ids) }
        }
    }

    // MARK: - Using snippets

    /// The snippet's text with placeholders filled in. Reads the clipboard, so call it before
    /// anything is written there.
    func expansion(of snippet: Snippet) -> ExpandedSnippet {
        let environment = LiveEnvironment(
            clipboard: clipboardText ?? { offset in offset == 0 ? NSPasteboard.general.string(forType: .string) : nil },
            library: library.value
        )
        return PlaceholderRenderer.expand(snippet.text, in: environment)
    }

    /// Pastes the snippet and gives the clipboard back afterwards.
    func paste(_ snippet: Snippet) {
        let expanded = expansion(of: snippet)
        PasteService.paste(.text(expanded.text), restoringClipboard: true, cursorBack: expanded.charactersAfterCursor ?? 0)
        recordUse(snippet)
    }

    func copy(_ snippet: Snippet) {
        PasteService.copy(.text(expansion(of: snippet).text))
        recordUse(snippet)
    }

    private func expand(keyword: String) {
        guard let snippet = library.value.keywordMap[keyword] else { return }
        let expanded = expansion(of: snippet)
        PasteService.replaceTyped(
            count: keyword.count,
            with: .text(expanded.text),
            cursorBack: expanded.charactersAfterCursor ?? 0
        )
        recordUse(snippet)
    }

    private func recordUse(_ snippet: Snippet) {
        usage.update { $0.recordUse(of: snippet.id, now: Date().timeIntervalSince1970) }
    }

    // MARK: - Editing

    /// Opens the editor for `snippet`, or for a new one (with `text` filled in, from Save as Snippet).
    func openEditor(editing snippet: Snippet? = nil, text: String? = nil) {
        reloadIfChangedOnDisk()
        editor?.close()
        let editor = SnippetEditorController(snippet: snippet, initialText: text) { [weak self] name, keyword, text in
            guard let self else { return nil }
            if let error = self.library.value.validate(name: name, keyword: keyword, excluding: snippet?.id) {
                return error.localizedDescription
            }
            let now = Date().timeIntervalSince1970
            self.updateLibrary { library in
                if let snippet {
                    library.update(id: snippet.id, name: name, keyword: keyword, text: text, now: now)
                } else {
                    library.add(name: name, keyword: keyword, text: text, now: now)
                }
            }
            return nil
        }
        editor.onClose = { [weak self] in self?.editor = nil }
        self.editor = editor
        editor.show()
    }

    func duplicate(_ snippet: Snippet) {
        updateLibrary { library in
            library.add(name: library.availableName("\(snippet.name) Copy"), keyword: "", text: snippet.text, now: Date().timeIntervalSince1970)
        }
    }

    func togglePin(_ id: String) {
        updateLibrary { $0.togglePin(id: id) }
    }

    func delete(_ id: String) {
        updateLibrary { $0.delete(id: id) }
    }

    // MARK: - Import / Export

    private func importSnippets(_ imported: [ImportedSnippet], from source: String) {
        guard !imported.isEmpty else {
            MenuStyle.showAlert("No snippets found", "\(source) has no snippets to import.")
            return
        }
        let summary = updateLibrary { $0.importSnippets(imported, now: Date().timeIntervalSince1970) }
        MenuStyle.showAlert("Imported from \(source)", summary.description)
    }

    private func importFromAlfred() {
        reloadIfChangedOnDisk()
        guard let preferences = SnippetImport.alfredPreferencesURL() else {
            MenuStyle.showAlert("Alfred's snippets weren't found", "Squire looks for the preferences folder named in ~/Library/Application Support/Alfred/prefs.json.", style: .warning)
            return
        }
        do {
            importSnippets(try SnippetImport.alfredSnippets(in: preferences), from: "Alfred")
        } catch {
            MenuStyle.showAlert("Can't read Alfred's snippets", error.localizedDescription, style: .warning)
        }
    }

    private func importFromFile() {
        reloadIfChangedOnDisk()
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.message = "Choose a snippets file exported from Raycast or Squire."
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else {
            NSApp.hide(nil)
            return
        }
        do {
            importSnippets(try SnippetImport.parseJSON(Data(contentsOf: url)), from: url.lastPathComponent)
        } catch {
            MenuStyle.showAlert("Can't import \(url.lastPathComponent)", error.localizedDescription, style: .warning)
        }
    }

    private func exportToFile() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "Snippets.json"
        panel.message = "Saved in Raycast's format, which Raycast and Squire can import."
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else {
            NSApp.hide(nil)
            return
        }
        do {
            try SnippetImport.exportJSON(library.value.snippets).write(to: url, options: .atomic)
            NSApp.hide(nil)
        } catch {
            MenuStyle.showAlert("Can't export snippets", error.localizedDescription, style: .warning)
        }
    }

    // MARK: - Feature

    var summary: String? {
        let count = library.value.snippets.count
        return "Snippets: \(count)"
    }

    func menuItems() -> [NSMenuItem] {
        reloadIfChangedOnDisk()
        let create = ActionMenuItem("Create Snippet…", symbol: "plus") { [weak self] in
            self?.openEditor()
        }
        let autoExpand = ActionMenuItem("Expand Keywords as You Type") { [weak self] in
            guard let self else { return }
            self.onChangeAutoExpand?(!self.settings.autoExpand)
        }
        if settings.autoExpand {
            autoExpand.image = expander.isWatching ? MenuStyle.enabledImage() : MenuStyle.infoImage()
            autoExpand.toolTip = expander.isWatching ? nil : "Needs Accessibility (System Settings → Privacy & Security → Accessibility)"
        }
        let alfred = ActionMenuItem("Import from Alfred") { [weak self] in self?.importFromAlfred() }
        let file = ActionMenuItem("Import from File…") { [weak self] in self?.importFromFile() }
        let export = ActionMenuItem("Export to File…") { [weak self] in self?.exportToFile() }
        export.isEnabled = !library.value.snippets.isEmpty
        let reveal = ActionMenuItem("Show snippets.json in Finder") {
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: Self.libraryPath)])
        }
        reveal.isEnabled = FileManager.default.fileExists(atPath: Self.libraryPath)
        return [create, autoExpand, .separator(), alfred, file, export, .separator(), reveal]
    }

    func willTerminate() {
        library.flush()
        usage.flush()
    }
}

/// Placeholders' view of the running app.
private struct LiveEnvironment: PlaceholderEnvironment {
    let clipboard: (Int) -> String?
    let library: SnippetLibrary
    let now = Date()

    func clipboardText(offset: Int) -> String? { clipboard(offset) }
    func snippetText(named name: String) -> String? { library.snippet(named: name)?.text }
    var calendar: Calendar { .autoupdatingCurrent }
    func makeUUID() -> String { UUID().uuidString }
}
