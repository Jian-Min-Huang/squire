import AppKit
import ClipboardCore
import SquireKit

/// Clipboard History: records every copy, keeps it for `retention-days`, and offers it in the
/// Clipboard & Snippets panel through `listSource`.
///
/// History lives in ~/Library/Application Support/Squire (owner-only), not ~/.config, so it never
/// ends up in someone's synced dotfiles.
@MainActor
final class ClipboardFeature: Feature {
    let id = ClipboardSettings.section
    let menuTitle = "Clipboard History"
    let menuSymbol = "doc.on.clipboard"

    static let historyPath = "\(Paths.dataDirectory)/clipboard-history.json"
    static let imagesDirectory = "\(Paths.dataDirectory)/clipboard-images"

    let store: JSONFileStore<ClipboardHistory>
    let images = ClipboardImageStore(directory: ClipboardFeature.imagesDirectory)
    let monitor = ClipboardMonitor()
    private(set) var settings = ClipboardSettings.defaults
    private(set) lazy var listSource = ClipboardListSource(feature: self)

    /// Opens the snippet editor with this text (Save as Snippet). Set by the app.
    var onSaveAsSnippet: ((String) -> Void)?
    /// Writes `retention-days` to config.json. Set by the app.
    var onChangeRetention: ((Int) -> Void)?

    private let problems: ProblemCenter
    private var pruneTimer: Timer?

    init(problems: ProblemCenter) {
        self.problems = problems
        store = JSONFileStore(path: Self.historyPath, default: ClipboardHistory(), isPrivate: true)
        store.onProblemChange = { [weak problems, id] message in problems?.set(id, message) }
        if let problem = store.problem {
            problems.set(id, problem)
        }
    }

    func start() {
        prune()
        images.deleteUnused(keeping: store.value.imageFiles)
        monitor.onCapture = { [weak self] capture in self?.record(capture) }
        monitor.start()
        // Items age out while Squire runs for days.
        let timer = Timer(timeInterval: 3600, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.prune() }
        }
        RunLoop.main.add(timer, forMode: .common)
        pruneTimer = timer
    }

    func apply(_ settings: ClipboardSettings) {
        let retentionChanged = settings.retentionDays != self.settings.retentionDays
        self.settings = settings
        monitor.ignoredBundleIDs = Set(settings.ignoredApps)
        if retentionChanged {
            prune()
        }
    }

    // MARK: - Recording

    private func record(_ capture: ClipboardMonitor.Capture) {
        let now = Date().timeIntervalSince1970
        switch capture.payload {
        case .text(let text):
            store.update { $0.record(.text(text), source: capture.source, now: now) }
        case .files(let paths):
            store.update { $0.record(.files(paths), source: capture.source, now: now) }
        case .image(let data, let isPNG):
            Task { [weak self] in
                guard let prepared = await ClipboardImageStore.prepare(data, isPNG: isPNG), let self else { return }
                do {
                    try self.images.save(prepared.png, as: prepared.image.file)
                    self.store.update { $0.record(.image(prepared.image), source: capture.source, now: now) }
                } catch {
                    self.problems.set("\(self.id)-images", "can't save a copied image: \(error.localizedDescription)")
                }
            }
        }
    }

    private func prune() {
        let removed = store.update { $0.prune(retentionDays: settings.retentionDays, now: Date().timeIntervalSince1970) }
        deleteImages(of: removed)
    }

    /// Deletes the image files of removed items that no remaining item shares.
    private func deleteImages(of removed: [ClipboardItem]) {
        let files = removed.compactMap { item -> String? in
            if case .image(let image) = item.content { return image.file }
            return nil
        }
        guard !files.isEmpty else { return }
        let used = store.value.imageFiles
        images.delete(files.filter { !used.contains($0) })
    }

    // MARK: - Item actions

    func pasteContent(of item: ClipboardItem) -> PasteService.Content? {
        switch item.content {
        case .text(let text):
            return .text(text)
        case .image(let image):
            return images.data(for: image.file).map { .image(png: $0) }
        case .files(let paths):
            return .files(paths.map { URL(fileURLWithPath: $0) })
        }
    }

    /// Pastes the item; the copy it makes moves it to the top of the history.
    func paste(_ item: ClipboardItem) {
        guard let content = pasteContent(of: item) else { return NSSound.beep() }
        PasteService.paste(content)
    }

    func copy(_ item: ClipboardItem) {
        guard let content = pasteContent(of: item) else { return NSSound.beep() }
        PasteService.copy(content)
    }

    func togglePin(_ id: String) {
        store.update { $0.togglePin(id: id) }
    }

    func delete(_ id: String) {
        guard let removed = store.update({ $0.delete(id: id) }) else { return }
        deleteImages(of: [removed])
    }

    func deleteAllUnpinned() {
        deleteImages(of: store.update { $0.deleteAllUnpinned() })
    }

    /// For snippets' `{clipboard}`: the clipboard's text now (offset 0), or the text copied
    /// `offset` text copies before it.
    func clipboardText(offset: Int) -> String? {
        let current = NSPasteboard.general.string(forType: .string)
        guard offset > 0 else { return current }
        // The history's latest text is usually what is on the clipboard now, but not when that
        // copy wasn't recorded (concealed, paused).
        let history = store.value
        let skip = history.text(offset: 0) == current ? offset : offset - 1
        return history.text(offset: skip)
    }

    // MARK: - Feature

    var summary: String? {
        let count = store.value.items.count
        return "Clipboard: \(count) item\(count == 1 ? "" : "s")"
    }

    func menuItems() -> [NSMenuItem] {
        let pause = ActionMenuItem("Pause Recording") { [weak self] in
            self?.monitor.isPaused.toggle()
        }
        pause.image = monitor.isPaused ? MenuStyle.enabledImage() : nil
        pause.toolTip = "Copies made while paused aren't kept. Squire starts recording again when it restarts."

        let retention = NSMenuItem(title: "Keep History For: \(ClipboardSettings.retentionTitle(settings.retentionDays))", action: nil, keyEquivalent: "")
        let retentionMenu = NSMenu()
        var choices = ClipboardSettings.retentionChoices
        if !choices.contains(settings.retentionDays) {
            choices.append(settings.retentionDays)
            choices.sort()
        }
        for days in choices {
            let item = ActionMenuItem(ClipboardSettings.retentionTitle(days)) { [weak self] in
                self?.onChangeRetention?(days)
            }
            item.image = days == settings.retentionDays ? MenuStyle.selectedImage() : nil
            retentionMenu.addItem(item)
        }
        retentionMenu.addItem(.separator())
        retentionMenu.addItem(MenuStyle.disabledNote("Pinned items are kept forever"))
        retention.submenu = retentionMenu

        let clear = ActionMenuItem("Clear History…") { [weak self] in
            guard let self else { return }
            let count = self.store.value.items.filter { !$0.pinned }.count
            guard count > 0 else {
                MenuStyle.showAlert("Nothing to clear", "Clipboard history has no unpinned items.")
                return
            }
            if MenuStyle.confirm("Clear clipboard history?", "This deletes \(count) unpinned item\(count == 1 ? "" : "s"). Pinned items stay.", button: "Clear") {
                self.deleteAllUnpinned()
            }
        }
        return [pause, retention, .separator(), clear]
    }

    func accessibilityGranted() {}

    func willTerminate() {
        store.flush()
    }
}
