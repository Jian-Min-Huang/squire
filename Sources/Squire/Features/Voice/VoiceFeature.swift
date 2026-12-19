import AppKit
import AVFoundation
import Security
import SquireKit
import VoiceCore

/// Voice Input: press the hotkey (Right Shift) to record and again to stop; the recording is
/// transcribed by the active provider, run through the voice commands and the active prompt
/// template, and pasted into the app in front. Esc cancels a recording. Formerly the standalone
/// PhemeMurmur app.
///
/// ```text
/// idle --[hotkey]--> recording --[hotkey]--> transcribing --[done]--> paste --> idle
///                              --[Esc]--> idle
/// ```
///
/// Settings are config.json's `voice` section; API keys are in the Keychain. The transcript is
/// pasted like a copy, not typed like a snippet: it stays on the clipboard and in clipboard
/// history, so a paste that missed its field can be done again.
@MainActor
final class VoiceFeature: Feature {
    let id = VoiceSettings.section
    let menuTitle = "Voice Input"
    let menuSymbol = "waveform"

    enum Activity {
        case idle
        case recording
        case transcribing
    }

    private(set) var activity = Activity.idle
    /// Why the last recording produced nothing ("Too short (0.3s)"), until the next one starts.
    private(set) var notice: String?
    /// True for a moment after `notice` is set, so the status icon flashes.
    private(set) var isFlashing = false
    private(set) var settings = VoiceSettings.defaults

    /// Called when `activity`, `notice` or `isFlashing` changes. Set by the app.
    var onStatusChange: (() -> Void)?
    /// Re-reads config.json before a recording; false when it just showed an alert instead. Set
    /// by the app.
    var reloadConfig: (() -> Bool)?
    /// Rewrites config.json's text with the edit and reads the file back. Set by the app.
    var editConfig: (((String) -> String?) -> Void)?

    private let problems: ProblemCenter
    private let hotkey: VoiceHotkey
    private let recorder = AudioRecorder()
    /// Built from `settings`; each OpenAI provider holds its API key.
    private var providers: [String: TranscriptionProvider] = [:]
    private var flashTask: Task<Void, Never>?

    init(problems: ProblemCenter, keyTap: KeyEventTap) {
        self.problems = problems
        hotkey = VoiceHotkey(tap: keyTap)
        hotkey.onToggle = { [weak self] in self?.toggle() }
        hotkey.onCancel = { [weak self] in self?.cancel() }
    }

    /// Builds the providers from the defaults when config.json couldn't be applied at launch.
    func start() {
        if providers.isEmpty {
            rebuildProviders()
        }
    }

    func apply(_ settings: VoiceSettings) {
        hotkey.key = settings.hotkey
        guard settings != self.settings || providers.isEmpty else { return }
        self.settings = settings
        rebuildProviders()
    }

    private var activeProvider: TranscriptionProvider? {
        providers[settings.activeProvider]
    }

    /// Providers read their API key when they're made, so this also runs after a key is saved.
    private func rebuildProviders() {
        var built: [String: TranscriptionProvider] = [:]
        for name in settings.providerNames {
            built[name] = Self.makeProvider(named: name)
        }
        providers = built
    }

    private static func makeProvider(named name: String) -> TranscriptionProvider {
        let type = ProviderType(providerName: name)
        switch type {
        case .openai:
            let apiKey = Keychain.apiKey(for: name) ?? ""
            return FallbackProvider(chain: type.fallbackChain) { model in
                OpenAIProvider(apiKey: apiKey, model: model)
            }
        case .apple:
            return FallbackProvider(chain: type.fallbackChain) { model in
                AppleSpeechProvider(model: model)
            }
        }
    }

    // MARK: - Recording

    private func toggle() {
        switch activity {
        case .idle:
            // The tap sees keys typed into Squire's own alerts too: Right Shift for a capital
            // letter in the API key field mustn't start a recording (or another alert).
            guard NSApp.modalWindow == nil else { return }
            // Pick up edits to config.json. If it is newly broken, this press is spent on the alert.
            guard reloadConfig?() ?? true else { return }
            startRecording()
        case .recording:
            stopAndTranscribe()
        case .transcribing:
            break
        }
    }

    private func startRecording() {
        let name = settings.activeProvider
        if let provider = activeProvider, !provider.isKeyConfigured {
            promptForAPIKey(name, title: "API key not set for \(name)", message: "Enter an API key to start using \(name), then press \(settings.hotkey.shortName) again.", style: .warning)
            return
        }
        guard microphoneAllowed() else { return }
        do {
            try recorder.startRecording()
        } catch {
            problems.set(id, "can't start recording: \(error.localizedDescription)")
            return
        }
        problems.set(id, nil)
        notice = nil
        isFlashing = false
        setActivity(.recording)
        NSSound(named: "Glass")?.play()
        print("Recording… Press \(settings.hotkey.shortName) to stop, Esc to cancel.")
    }

    /// Whether recording can start. Squire asks for the microphone the first time; denied, it
    /// says where to allow it, rather than recording silence.
    private func microphoneAllowed() -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            return true
        case .notDetermined:
            Task {
                let granted = await AVCaptureDevice.requestAccess(for: .audio)
                print(granted ? "Microphone access granted; press \(self.settings.hotkey.shortName) to record." : "Microphone access denied.")
                if !granted {
                    self.problems.set(self.id, Self.microphoneDenied)
                }
            }
            return false
        default:
            problems.set(id, Self.microphoneDenied)
            NSSound.beep()
            return false
        }
    }

    private static let microphoneDenied = "no microphone access; allow Squire in System Settings → Privacy & Security → Microphone"

    private func cancel() {
        guard activity == .recording else { return }
        if case .success(let fileURL) = recorder.stopRecording() {
            try? FileManager.default.removeItem(at: fileURL)
        }
        setActivity(.idle)
        NSSound(named: "Funk")?.play()
        print("Recording cancelled.")
    }

    private func stopAndTranscribe() {
        let fileURL: URL
        switch recorder.stopRecording() {
        case .success(let url):
            fileURL = url
        case .noAudio:
            setActivity(.idle)
            print("No audio captured.")
            return
        case .tooShort(let duration):
            setActivity(.idle)
            flash("Too short (\(String(format: "%.1f", duration))s)")
            return
        }
        NSSound(named: "Bottle")?.play()
        guard let provider = activeProvider else {
            // Can't happen: the providers are built from the same settings.
            try? FileManager.default.removeItem(at: fileURL)
            setActivity(.idle)
            return
        }

        let template = settings.activePromptTemplate
        let commands = settings.voiceCommands
        let prefix = settings.prefix
        print("Transcribing via \(settings.activeProvider) with template \(settings.activePromptTemplateName) (language: \(template?.language ?? "auto"), prompt: \(template?.prompt == nil ? "none" : "yes"))")
        setActivity(.transcribing)
        Task {
            defer { try? FileManager.default.removeItem(at: fileURL) }
            do {
                let transcript = try await provider.transcribe(fileURL: fileURL, language: template?.language)
                guard transcript != "__SILENCE__" else {
                    print("Silence detected, nothing to paste.")
                    self.setActivity(.idle)
                    return
                }
                // Voice commands run first, while their Chinese trigger words are still in the
                // transcript, so a template's prompt gets text that already has the dictated line
                // breaks and numbering.
                var text = VoiceCommandProcessor.process(transcript, commands: commands)
                if let prompt = template?.prompt {
                    text = try await provider.postProcess(text: text, prompt: prompt)
                }
                PasteService.paste(.text(prefix + text))
            } catch {
                self.problems.set(self.id, "transcription failed: \(error.localizedDescription)")
            }
            self.setActivity(.idle)
        }
    }

    private func setActivity(_ activity: Activity) {
        self.activity = activity
        onStatusChange?()
    }

    /// Shows `notice` in the status line and flashes the status icon for three seconds.
    private func flash(_ notice: String) {
        print(notice)
        self.notice = notice
        isFlashing = true
        onStatusChange?()
        flashTask?.cancel()
        flashTask = Task {
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            self.isFlashing = false
            self.onStatusChange?()
        }
    }

    // MARK: - Status

    /// The status bar icon while voice input is busy or has just flashed a notice, else nil.
    var statusIcon: (symbol: String, color: NSColor)? {
        switch activity {
        case .recording:    return ("record.circle", .systemRed)
        case .transcribing: return ("text.bubble", .systemBlue)
        case .idle:         return isFlashing ? ("exclamationmark.triangle", .systemOrange) : nil
        }
    }

    /// The status line while voice input is busy, else nil.
    var activityLine: String? {
        switch activity {
        case .recording:    return "Recording… (\(settings.hotkey.shortName) to stop, Esc to cancel)"
        case .transcribing: return "Transcribing…"
        case .idle:         return nil
        }
    }

    // MARK: - API keys

    /// Asks for `name`'s API key and saves it to the Keychain. Returns whether one was saved.
    @discardableResult
    private func promptForAPIKey(_ name: String, title: String, message: String, style: NSAlert.Style) -> Bool {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.alertStyle = style
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 320, height: 24))
        field.placeholderString = "API key"
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        NSApp.activate(ignoringOtherApps: true)
        let response = alert.runModal()
        // Hand the keyboard back, so the next transcript is pasted where it was going.
        NSApp.hide(nil)
        guard response == .alertFirstButtonReturn else { return false }

        let key = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return false }
        let status = Keychain.saveAPIKey(key, for: name)
        guard status == errSecSuccess else {
            ErrorLog.append(context: "keychain-save", message: "\(name): \(Keychain.message(for: status))")
            MenuStyle.showAlert("Can't save the API key", "Could not save the key to the Keychain: \(Keychain.message(for: status))", style: .warning)
            return false
        }
        rebuildProviders()
        print("Saved the API key for \(name)")
        return true
    }

    // MARK: - Menu

    private static let providersPath = [VoiceSettings.section, VoiceSettings.CodingKeys.providers.rawValue]
    private static let templatesPath = [VoiceSettings.section, VoiceSettings.CodingKeys.promptTemplates.rawValue]

    var summary: String? { nil }

    func menuItems() -> [NSMenuItem] {
        [providerMenu(), promptMenu(), hotkeyMenu(), voiceCommandMenu()]
    }

    private func providerMenu() -> NSMenuItem {
        let menu = NSMenu()
        let active = settings.activeProvider
        let template = settings.activePromptTemplateName
        let templateHasPrompt = settings.activePromptTemplate?.prompt != nil
        for name in settings.providerNames {
            let item = ActionMenuItem(name) { [weak self] in self?.selectProvider(name) }
            item.image = name == active ? MenuStyle.selectedImage() : nil
            if templateHasPrompt, !ProviderType(providerName: name).supportsPrompt {
                item.isEnabled = false
                item.toolTip = "\(template) is OpenAI only"
            }
            menu.addItem(item)
        }
        if activeProvider?.requiresAPIKey == true {
            menu.addItem(.separator())
            menu.addItem(ActionMenuItem("Set API Key for \(active)…") { [weak self] in
                self?.promptForAPIKey(active, title: "Set API Key for \(active)", message: "The key will be saved to the Keychain.", style: .informational)
            })
        }
        let title = activeProvider.map { "Provider: \(active) (\($0.modelName))" } ?? "Provider"
        return Self.submenuItem(title, symbol: "cloud", menu)
    }

    private func selectProvider(_ name: String) {
        if let provider = providers[name], !provider.isKeyConfigured {
            // Only switch once it has a key.
            let saved = promptForAPIKey(name, title: "API key not set for \(name)", message: "Enter an API key to start using \(name).", style: .warning)
            guard saved else { return }
        }
        let path = Self.providersPath
        editConfig?({ JSONEdit.markingActive(name, in: path, of: $0) })
    }

    private func promptMenu() -> NSMenuItem {
        let menu = NSMenu()
        let active = settings.activePromptTemplateName
        // Post-processing prompts run through OpenAI chat completions; Apple can't apply them.
        let providerSupportsPrompt = ProviderType(providerName: settings.activeProvider).supportsPrompt
        let path = Self.templatesPath
        for (name, template) in settings.promptTemplates.sorted(by: { $0.key < $1.key }) {
            let hasPrompt = template.prompt != nil
            let item = ActionMenuItem(hasPrompt ? "\(name) (OpenAI only)" : name) { [weak self] in
                self?.editConfig?({ JSONEdit.markingActive(name, in: path, of: $0) })
            }
            item.image = name == active ? MenuStyle.selectedImage() : nil
            item.isEnabled = !hasPrompt || providerSupportsPrompt
            menu.addItem(item)
        }
        return Self.submenuItem("Prompt: \(active)", symbol: "text.bubble", menu)
    }

    private func hotkeyMenu() -> NSMenuItem {
        let menu = NSMenu()
        for key in HotkeyKey.allCases {
            let item = ActionMenuItem(key.displayName) { [weak self] in
                let path = [VoiceSettings.section, VoiceSettings.CodingKeys.hotkey.rawValue]
                self?.editConfig?({ JSONEdit.setting(path, to: JSONEdit.string(key.rawValue), in: $0) })
            }
            item.image = key == settings.hotkey ? MenuStyle.selectedImage() : nil
            menu.addItem(item)
        }
        let item = Self.submenuItem("Hotkey: \(settings.hotkey.shortName)", symbol: "keyboard", menu)
        if !hotkey.isWatching {
            item.toolTip = "Needs Accessibility (System Settings → Privacy & Security → Accessibility)"
        }
        return item
    }

    private func voiceCommandMenu() -> NSMenuItem {
        let menu = NSMenu()
        let enabled = settings.voiceCommands
        for command in VoiceCommand.allCases {
            let item = ActionMenuItem(command.displayName) { [weak self] in
                var commands = enabled
                if !commands.insert(command).inserted {
                    commands.remove(command)
                }
                let names = VoiceCommand.allCases.filter(commands.contains).map(\.rawValue)
                let path = [VoiceSettings.section, VoiceSettings.CodingKeys.voiceCommands.rawValue]
                self?.editConfig?({ JSONEdit.setting(path, to: JSONEdit.stringArray(names), in: $0) })
            }
            item.image = MenuStyle.checkboxImage(checked: enabled.contains(command))
            menu.addItem(item)
        }
        let summary: String
        switch enabled.count {
        case 0:                           summary = "Off"
        case VoiceCommand.allCases.count: summary = "All"
        default:                          summary = "\(enabled.count)/\(VoiceCommand.allCases.count)"
        }
        return Self.submenuItem("Voice Commands: \(summary)", symbol: "paragraphsign", menu)
    }

    private static func submenuItem(_ title: String, symbol: String, _ menu: NSMenu) -> NSMenuItem {
        menu.autoenablesItems = false
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.image = PanelStyle.symbol(symbol)
        item.submenu = menu
        return item
    }

    // MARK: - Feature

    func accessibilityGranted() {
        let watching = hotkey.start()
        problems.set("\(id)-hotkey", watching ? nil : "can't watch the \(settings.hotkey.shortName) key for voice input")
    }

    func willTerminate() {
        flashTask?.cancel()
        guard activity == .recording, case .success(let fileURL) = recorder.stopRecording() else { return }
        try? FileManager.default.removeItem(at: fileURL)
    }
}
