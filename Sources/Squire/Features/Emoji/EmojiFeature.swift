import AppKit
import EmojiCore
import SquireKit

/// Emoji & Symbols: Raycast-style emoji and symbol search on its own shortcut, in English and
/// Traditional Chinese, pasting the chosen one into the app in front. Formerly the standalone
/// EmojiPicker app.
///
/// Pins and custom keywords live in ~/.config/squire so they can be synced; how often each emoji
/// is used lives in Application Support, so syncing doesn't churn on every paste (as with
/// snippets). Both are re-read when they change on disk.
@MainActor
final class EmojiFeature: Feature {
    let id = "emoji"
    let menuTitle = "Emoji & Symbols"
    let menuSymbol = "face.smiling"

    static let userDataPath = "\(Paths.configDirectory)/emoji-user-data.json"
    static let usagePath = "\(Paths.dataDirectory)/emoji-usage.json"

    let userData: JSONFileStore<EmojiUserData>
    let usage: JSONFileStore<EmojiUsage>

    private let problems: ProblemCenter
    /// Nil until emoji.json is loaded, and when it can't be.
    private var picker: EmojiPickerController?
    private var host: PanelHost?
    /// "Emoji: 1914, Symbols: 1320" for the menu, and where the data came from.
    private var catalogNote: (title: String, toolTip: String)?

    init(problems: ProblemCenter) {
        self.problems = problems
        let fm = FileManager.default
        let isFirstRun = !fm.fileExists(atPath: Self.userDataPath) && !fm.fileExists(atPath: Self.usagePath)
        userData = JSONFileStore(path: Self.userDataPath, default: EmojiUserData())
        usage = JSONFileStore(path: Self.usagePath, default: EmojiUsage(), isPrivate: true)
        userData.onProblemChange = { [weak problems, id] message in problems?.set(id, message) }
        usage.onProblemChange = { [weak problems, id] message in problems?.set("\(id)-usage", message) }
        if let problem = userData.problem { problems.set(id, problem) }
        if let problem = usage.problem { problems.set("\(id)-usage", problem) }
        if isFirstRun {
            importFromEmojiPicker()
        }
    }

    /// The first time Squire has no emoji data of its own, it takes over the standalone
    /// EmojiPicker's pins, keywords and ranking. EmojiPicker's file stays where it is.
    private func importFromEmojiPicker() {
        let path = EmojiPickerImport.legacyPath
        guard let data = FileManager.default.contents(atPath: path) else { return }
        do {
            let imported = try EmojiPickerImport.parse(data)
            userData.update { $0 = imported.userData }
            usage.update { $0 = imported.usage }
            print("Imported EmojiPicker's pins, keywords and ranking from \(path)")
        } catch {
            ErrorLog.append(context: id, message: "can't import \(path): \(error.localizedDescription)")
        }
    }

    /// Loads emoji.json from the app bundle, leaving out what this Mac can't draw, and builds the
    /// picker.
    func start() {
        guard let url = Bundle.main.url(forResource: "emoji", withExtension: "json") else {
            problems.set("\(id)-catalog", "emoji.json is missing from the app bundle; build it with `make app`")
            return
        }
        do {
            let full = try EmojiCatalog(data: Data(contentsOf: url))
            let (catalog, hidden) = try EmojiRenderSupport.drawable(full)
            let picker = EmojiPickerController(feature: self, search: EmojiSearch(catalog: catalog))
            let host = PanelHost(content: picker, size: EmojiPickerController.panelSize)
            host.panel.shortcutHandler = { [weak picker] event in picker?.handleShortcut(event) ?? false }
            picker.onDismiss = { [weak host] in host?.hide() }
            self.picker = picker
            self.host = host

            let symbols = catalog.emojis.filter(\.isSymbol).count
            let emoji = catalog.emojis.count - symbols
            let hiddenNote = hidden > 0 ? "\n\(hidden) hidden: this Mac can't draw them yet" : ""
            catalogNote = ("Emoji: \(emoji), Symbols: \(symbols)", "Data: \(catalog.source)\(hiddenNote)")
            problems.set("\(id)-catalog", nil)
            print("Loaded \(emoji) emoji and \(symbols) symbols from \(catalog.source); hidden \(hidden) this Mac can't draw")
        } catch {
            problems.set("\(id)-catalog", error.localizedDescription)
        }
    }

    // MARK: - Picker

    var isPickerVisible: Bool { host?.isVisible ?? false }

    func showPicker(context: PanelContext) {
        guard let picker, let host else {
            NSSound.beep()
            return
        }
        // Pick up pins and keywords synced from another Mac.
        userData.reloadIfChangedOnDisk()
        usage.reloadIfChangedOnDisk()
        host.show()
        picker.prepareForShow(context: context)
    }

    func hidePicker() {
        host?.hide()
    }

    /// Pastes `emoji` into the app in front and counts a use. Like a snippet it is typed rather
    /// than copied: the clipboard gets its previous contents back and history doesn't record it.
    /// Without Accessibility it asks for the permission instead.
    func paste(_ emoji: Emoji, context: PanelContext) {
        guard context.canPaste else {
            PasteService.onPasteWithoutPermission?()
            return
        }
        PasteService.paste(.text(emoji.displaySymbol), restoringClipboard: true)
        usage.update { $0.uprank(emoji.emoji, now: Date().timeIntervalSince1970) }
    }

    /// Copy Unicode and Copy All Emoji in a section: a real copy, kept in clipboard history.
    func copy(_ text: String) {
        PasteService.copy(text)
    }

    // MARK: - Feature

    var summary: String? { nil }

    func menuItems() -> [NSMenuItem] {
        var items: [NSMenuItem] = []
        if let catalogNote {
            let note = MenuStyle.disabledNote(catalogNote.title)
            note.toolTip = catalogNote.toolTip
            items += [note, .separator()]
        }
        let reveal = ActionMenuItem("Show Pins & Keywords File in Finder") {
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: Self.userDataPath)])
        }
        reveal.toolTip = Self.userDataPath
        reveal.isEnabled = FileManager.default.fileExists(atPath: Self.userDataPath)
        items.append(reveal)
        return items
    }

    func accessibilityGranted() {}

    func willTerminate() {
        userData.flush()
        usage.flush()
    }
}
