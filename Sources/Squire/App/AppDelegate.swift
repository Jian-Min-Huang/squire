import AppKit
import ClipboardCore
import EmojiCore
import SnippetCore
import SquireKit
import VoiceCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private static let statusSymbol = "shield.lefthalf.filled"

    // Each feature has its own global shortcut. Change one here and rebuild.
    /// Clipboard & Snippets panel, as Alfred's clipboard viewer.
    static let clipboardHotkey = KeyShortcut.character("v", [.shift, .command])
    /// The same panel opened on the Snippets filter; nil for none (Tab from ⇧⌘V gets there).
    static let snippetsHotkey: KeyShortcut? = nil
    /// Emoji & Symbols picker. Also macOS's own Emoji & Symbols shortcut, which Carbon takes over
    /// while Squire runs.
    static let emojiHotkey = KeyShortcut(.space, [.control, .command])

    private var statusItem: NSStatusItem!
    private let statusMenu = NSMenu()
    private let problems = ProblemCenter()
    private let hotkeys = HotkeyManager()
    private let keyTap = KeyEventTap()
    private let launchAtLogin = LaunchAtLogin()
    private var accessibilityPollTimer: Timer?

    private var clipboard: ClipboardFeature!
    private var snippets: SnippetFeature!
    private var emoji: EmojiFeature!
    private var voice: VoiceFeature!
    private var features: [Feature] = []

    private var clipboardPanel: SearchPanelController!
    private var clipboardPanelHost: PanelHost!

    // Settings from config.json; defaults until it has been read.
    private var config = AppConfig.defaults
    /// The config.json contents last applied, so an unchanged file isn't applied again.
    private var appliedConfigData: Data?
    /// The broken config.json contents already reported, so one mistake is alerted once.
    private var reportedConfigData: Data?

    func applicationDidFinishLaunching(_ notification: Notification) {
        installMainMenu()
        setupStatusItem()
        problems.onChange = { [weak self] in self?.refreshStatusIcon() }

        clipboard = ClipboardFeature(problems: problems)
        snippets = SnippetFeature(problems: problems, keyTap: keyTap)
        emoji = EmojiFeature(problems: problems)
        voice = VoiceFeature(problems: problems, keyTap: keyTap)
        // Also the order of their submenus in the status menu.
        features = [clipboard, snippets, voice, emoji]
        connectFeatures()
        setupClipboardPanel()

        AppConfig.createDefaultIfNeeded()
        AppConfig.addVoiceSectionIfNeeded()
        reloadConfig(alert: true)
        clipboard.start()
        snippets.start()
        emoji.start()
        voice.start()
        registerHotkeys()
        checkAccessibility()
        refreshStatusIcon()
        print("Squire ready.")
    }

    func applicationWillTerminate(_ notification: Notification) {
        features.forEach { $0.willTerminate() }
    }

    /// Wires features to each other and to config.json, through closures, so neither feature
    /// knows the other's type.
    private func connectFeatures() {
        snippets.clipboardText = { [weak clipboard] offset in clipboard?.clipboardText(offset: offset) }
        clipboard.onSaveAsSnippet = { [weak snippets] text in snippets?.openEditor(text: text) }
        clipboard.onChangeRetention = { [weak self] days in
            self?.saveSetting([ClipboardSettings.section, ClipboardSettings.CodingKeys.retentionDays.rawValue], json: "\(days)")
        }
        snippets.onChangeAutoExpand = { [weak self] enabled in
            self?.saveSetting([SnippetSettings.section, SnippetSettings.CodingKeys.autoExpand.rawValue], json: "\(enabled)")
        }
        voice.editConfig = { [weak self] edit in self?.editConfig(edit) }
        voice.reloadConfig = { [weak self] in self?.reloadConfig(alert: true) ?? true }
        voice.onStatusChange = { [weak self] in self?.refreshStatusIcon() }
        // Typing a keyword into Squire's own windows (the snippet editor's Keyword field, the
        // panel's search field) mustn't expand it. Ask whether one of them has keyboard focus,
        // not whether Squire is active: a menu bar app's window can take the keyboard without
        // Squire becoming the active app (the panel never activates it, and since macOS 14
        // activating from the status menu isn't guaranteed), and then `isActive` stays false.
        snippets.expander.shouldIgnore = {
            NSApp.isActive || NSApp.windows.contains { $0.isKeyWindow }
        }
        PasteService.onPasteWithoutPermission = { [weak self] in
            PasteService.promptAccessibility()
            self?.pollForAccessibility()
            self?.refreshStatusIcon()
        }
    }

    // MARK: - Clipboard & Snippets panel

    private func setupClipboardPanel() {
        let panel = SearchPanelController(
            sources: [snippets.listSource, clipboard.listSource],
            placeholder: "Search Clipboard & Snippets…"
        )
        let host = PanelHost(content: panel, size: SearchPanelController.panelSize)
        host.panel.shortcutHandler = { [weak panel] event in panel?.handleShortcut(event) ?? false }
        panel.onDismiss = { [weak host] in host?.hide() }
        panel.footerStatus = { [weak clipboard] in
            clipboard?.monitor.isPaused == true ? "Clipboard recording is paused" : nil
        }
        clipboardPanel = panel
        clipboardPanelHost = host
    }

    private func toggleClipboardPanel(filter: String?) {
        if clipboardPanelHost.isVisible {
            clipboardPanelHost.hide()
            return
        }
        // Pick up edits to config.json. If it is newly broken, this press is spent on the alert.
        guard reloadConfig(alert: true) else { return }
        clipboardPanelHost.show()
        clipboardPanel.prepareForShow(filter: filter, context: currentPanelContext())
    }

    private func toggleEmojiPicker() {
        if emoji.isPickerVisible {
            emoji.hidePicker()
            return
        }
        guard reloadConfig(alert: true) else { return }
        emoji.showPicker(context: currentPanelContext())
    }

    /// Captured as a panel opens: Squire's panels don't activate Squire, so the app in front is
    /// the one a paste goes to.
    private func currentPanelContext() -> PanelContext {
        PanelContext(
            canPaste: PasteService.canPaste,
            targetAppName: NSWorkspace.shared.frontmostApplication?.localizedName
        )
    }

    // MARK: - Hotkeys

    private func registerHotkeys() {
        var bindings: [(KeyShortcut, String, () -> Void)] = [
            (Self.clipboardHotkey, "Clipboard & Snippets", { [weak self] in self?.toggleClipboardPanel(filter: nil) }),
            (Self.emojiHotkey, "Emoji & Symbols", { [weak self] in self?.toggleEmojiPicker() }),
        ]
        if let snippetsHotkey = Self.snippetsHotkey {
            bindings.append((snippetsHotkey, "Snippets", { [weak self] in
                self?.toggleClipboardPanel(filter: SnippetListSource.filter.id)
            }))
        }
        var failures: [String] = []
        for (shortcut, name, action) in bindings {
            let status = hotkeys.register(shortcut, action: action)
            if status == noErr {
                print("Registered \(shortcut.displayString) for \(name)")
            } else {
                failures.append(HotkeyManager.describe(status, for: shortcut))
            }
        }
        problems.set("hotkey", failures.isEmpty ? nil : failures.joined(separator: "; "))
    }

    // MARK: - Accessibility

    /// Pasting (clipboard items, snippets, emoji), keyword expansion and the voice input hotkey
    /// need Accessibility; without it Squire still records the clipboard. Asks once at launch and
    /// notices the grant without a restart.
    private func checkAccessibility() {
        if PasteService.canPaste {
            features.forEach { $0.accessibilityGranted() }
            return
        }
        print("Accessibility permission needed to paste and expand snippets. Prompting...")
        PasteService.promptAccessibility()
        pollForAccessibility()
    }

    private func pollForAccessibility() {
        guard accessibilityPollTimer == nil else { return }
        let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] timer in
            guard PasteService.canPaste else { return }
            timer.invalidate()
            MainActor.assumeIsolated {
                guard let self else { return }
                self.accessibilityPollTimer = nil
                self.features.forEach { $0.accessibilityGranted() }
                self.refreshStatusIcon()
                print("Accessibility granted. Paste, keyword expansion and voice input enabled.")
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        accessibilityPollTimer = timer
    }

    // MARK: - Config

    /// Re-reads config.json and applies it if it changed since the last successful load. When the
    /// file can't be used, the settings already applied stay and the problem is reported once:
    /// logged, shown in the status line, and (with `alert`) in an alert. Returns false only when
    /// it just showed that alert.
    @discardableResult
    private func reloadConfig(alert: Bool) -> Bool {
        AppConfig.createDefaultIfNeeded()
        guard let data = FileManager.default.contents(atPath: AppConfig.path) else {
            return configFailed("Cannot read \(AppConfig.path)", data: Data(), alert: alert)
        }
        guard data != appliedConfigData else { return true }
        let parsed: AppConfig
        do {
            parsed = try AppConfig.parse(data)
        } catch {
            return configFailed(error.localizedDescription, data: data, alert: alert)
        }
        appliedConfigData = data
        reportedConfigData = nil
        problems.set("config", nil)
        config = parsed
        clipboard.apply(parsed.clipboard)
        snippets.apply(parsed.snippets)
        voice.apply(parsed.voice)
        return true
    }

    private func configFailed(_ message: String, data: Data, alert: Bool) -> Bool {
        guard data != reportedConfigData else { return true }
        reportedConfigData = data
        problems.set("config", "Invalid config: \(message)")
        guard alert else { return true }
        showConfigAlert(message)
        return false
    }

    /// Shows why config.json can't be used. The status line only fits the start of the message.
    private func showConfigAlert(_ message: String) {
        // A hotkey press while the alert is open would otherwise stack another one on top.
        guard NSApp.modalWindow == nil else { return }
        let alert = NSAlert()
        alert.messageText = "config.json can't be used"
        alert.informativeText = "\(message)\n\nFix \(AppConfig.path). Until then Squire keeps its last working settings, and reads the file again the next time you press a Squire shortcut."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Show in Finder")
        alert.addButton(withTitle: "OK")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: AppConfig.path)])
        } else {
            NSApp.hide(nil)
        }
    }

    /// Menu choices are written to config.json and then read back, so the file stays the single
    /// source of truth.
    private func saveSetting(_ keyPath: [String], json value: String) {
        editConfig { JSONEdit.setting(keyPath, to: value, in: $0) }
    }

    private func editConfig(_ edit: (String) -> String?) {
        guard AppConfig.edit(edit) else {
            let reason = problems.message(for: "config") ?? "config.json can't be read, isn't a JSON object, or lacks the section being changed"
            showConfigAlert("Can't save the change. \(reason)")
            return
        }
        reloadConfig(alert: true)
    }

    // MARK: - Status menu

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusMenu.autoenablesItems = false
        statusMenu.delegate = self
        statusItem.menu = statusMenu
        launchAtLogin.onStateChange = { [weak self] _ in self?.rebuildStatusMenu() }
        rebuildStatusMenu()
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        guard menu === statusMenu else { return }
        launchAtLogin.refresh()
        // Show hand edits to config.json; any alert waits for the next hotkey press.
        reloadConfig(alert: false)
        rebuildStatusMenu()
    }

    /// The whole menu is rebuilt each time it opens, so every item shows the current state.
    private func rebuildStatusMenu() {
        let menu = statusMenu
        menu.removeAllItems()
        menu.addItem(ActionMenuItem("About Squire", symbol: "info.circle") { [weak self] in self?.showAboutPanel() })
        menu.addItem(.separator())

        let open = ActionMenuItem("Clipboard & Snippets", symbol: "magnifyingglass", keyEquivalent: Self.clipboardHotkey.menuKeyEquivalent) { [weak self] in
            self?.toggleClipboardPanel(filter: nil)
        }
        open.keyEquivalentModifierMask = Self.clipboardHotkey.modifiers
        menu.addItem(open)
        let openEmoji = ActionMenuItem("Emoji & Symbols", symbol: "face.smiling", keyEquivalent: Self.emojiHotkey.menuKeyEquivalent) { [weak self] in
            self?.toggleEmojiPicker()
        }
        openEmoji.keyEquivalentModifierMask = Self.emojiHotkey.modifiers
        menu.addItem(openEmoji)

        let status = NSMenuItem(title: statusTitle, action: nil, keyEquivalent: "")
        status.image = PanelStyle.symbol(problems.problems.isEmpty ? Self.statusSymbol : "exclamationmark.triangle")
        status.toolTip = problems.problems.isEmpty ? nil : problems.problems.map(\.message).joined(separator: "\n")
        status.isEnabled = false
        menu.addItem(status)
        let summary = features.compactMap(\.summary).joined(separator: " · ")
        if !summary.isEmpty {
            let info = MenuStyle.disabledNote(summary)
            info.image = PanelStyle.symbol("tray.full")
            menu.addItem(info)
        }

        menu.addItem(.separator())
        for feature in features {
            let item = NSMenuItem(title: feature.menuTitle, action: nil, keyEquivalent: "")
            item.image = PanelStyle.symbol(feature.menuSymbol)
            let submenu = NSMenu()
            submenu.autoenablesItems = false
            feature.menuItems().forEach(submenu.addItem)
            item.submenu = submenu
            menu.addItem(item)
        }

        menu.addItem(.separator())
        menu.addItem(ActionMenuItem("Open Configs & Logs Folder", symbol: "folder") {
            try? Paths.ensureDirectory(Paths.configDirectory)
            NSWorkspace.shared.open(URL(fileURLWithPath: Paths.configDirectory))
        })

        menu.addItem(.separator())
        menu.addItem(launchAtLoginMenuItem())

        menu.addItem(.separator())
        menu.addItem(ActionMenuItem("Quit", symbol: "power", keyEquivalent: "q") { [weak self] in self?.quit() })
    }

    private var statusTitle: String {
        if let activity = voice?.activityLine {
            return "Status: \(activity)"
        }
        if let problem = problems.problems.first {
            return "Status: Error: \(Self.truncate(problem.message))"
        }
        if !PasteService.canPaste {
            return "Status: Grant Accessibility to paste and dictate"
        }
        if let notice = voice?.notice {
            return "Status: \(notice)"
        }
        return "Status: Ready"
    }

    /// Recording and transcribing show over everything else; then any problem.
    private func refreshStatusIcon() {
        guard let button = statusItem?.button else { return }
        let symbol: (name: String, color: NSColor?)
        if let voiceIcon = voice?.statusIcon {
            symbol = (voiceIcon.symbol, voiceIcon.color)
        } else if !problems.problems.isEmpty {
            symbol = ("exclamationmark.triangle", .systemOrange)
        } else {
            symbol = (Self.statusSymbol, nil)
        }
        let sizeConfig = NSImage.SymbolConfiguration(pointSize: 16, weight: .regular, scale: .medium)
        let config = symbol.color.map { sizeConfig.applying(NSImage.SymbolConfiguration(paletteColors: [$0])) } ?? sizeConfig
        if let image = NSImage(systemSymbolName: symbol.name, accessibilityDescription: "Squire")?.withSymbolConfiguration(config) {
            image.isTemplate = symbol.color == nil
            button.image = image
            button.title = ""
        } else {
            button.image = nil
            button.title = "Squire"
        }
    }

    private func launchAtLoginMenuItem() -> NSMenuItem {
        let item = ActionMenuItem("Launch at Login") { [weak self] in self?.launchAtLogin.handleClick() }
        // Always render via image; never use NSMenuItem.state, so the native checkmark doesn't
        // stack on the green check.
        switch launchAtLogin.state {
        case .enabled:
            item.image = MenuStyle.enabledImage()
        case .disabled:
            item.image = nil
        case .requiresApproval:
            item.image = MenuStyle.infoImage()
            item.toolTip = "Approve in System Settings → General → Login Items"
        case .failed(let message):
            item.image = MenuStyle.infoImage()
            item.toolTip = message
        }
        return item
    }

    private func showAboutPanel() {
        let hash = Bundle.main.object(forInfoDictionaryKey: "GitCommitHash") as? String ?? ""
        let date = Bundle.main.object(forInfoDictionaryKey: "GitCommitDate") as? String ?? ""
        var options: [NSApplication.AboutPanelOptionKey: Any] = [:]
        let detail = [hash, date].filter { !$0.isEmpty }.joined(separator: ",")
        if !detail.isEmpty {
            options[.applicationVersion] = detail
        }
        NSApp.activate(ignoringOtherApps: true)
        NSApp.orderFrontStandardAboutPanel(options: options)
    }

    private func quit() {
        accessibilityPollTimer?.invalidate()
        hotkeys.unregisterAll()
        keyTap.stop()
        NSApp.terminate(nil)
    }

    /// A minimal main menu with Edit shortcuts. Squire is LSUIElement, so the menu isn't shown,
    /// but ⌘X/C/V/A/Z need it to work in the panel's search field and the snippet editor.
    private func installMainMenu() {
        let mainMenu = NSMenu()
        let editMenuItem = NSMenuItem()
        mainMenu.addItem(editMenuItem)
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(NSMenuItem(title: "Undo", action: Selector(("undo:")), keyEquivalent: "z"))
        let redo = NSMenuItem(title: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.shift, .command]
        editMenu.addItem(redo)
        editMenu.addItem(.separator())
        editMenu.addItem(NSMenuItem(title: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x"))
        editMenu.addItem(NSMenuItem(title: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c"))
        editMenu.addItem(NSMenuItem(title: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v"))
        editMenu.addItem(NSMenuItem(title: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a"))
        editMenuItem.submenu = editMenu
        NSApp.mainMenu = mainMenu
    }

    private static func truncate(_ message: String, limit: Int = 60) -> String {
        let flattened = message.replacingOccurrences(of: "\n", with: " ")
        guard flattened.count > limit else { return flattened }
        return String(flattened.prefix(limit - 1)) + "…"
    }
}
