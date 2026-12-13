import AppKit
import SnippetCore

/// The window for creating or editing a snippet: name, keyword, and the text with an Insert
/// Placeholder menu. A regular window rather than the panel, so it stays open while the user
/// copies things from other apps into it.
@MainActor
final class SnippetEditorController: NSObject, NSWindowDelegate {
    /// Saves; returns why it can't, or nil when saved.
    typealias Save = (_ name: String, _ keyword: String, _ text: String) -> String?

    var onClose: (() -> Void)?

    private let window: EditorWindow
    private let nameField = NSTextField()
    private let keywordField = NSTextField()
    private let textView = NSTextView()
    private let errorLabel = NSTextField(wrappingLabelWithString: "")
    private let save: Save
    private let isNew: Bool

    init(snippet: Snippet?, initialText: String?, save: @escaping Save) {
        self.save = save
        self.isNew = snippet == nil
        window = EditorWindow(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 460),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        super.init()
        window.title = snippet == nil ? "New Snippet" : "Edit Snippet"
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 460, height: 360)
        window.delegate = self
        window.onSave = { [weak self] in self?.commit() }
        window.onCancel = { [weak self] in self?.close() }
        buildContent()
        nameField.stringValue = snippet?.name ?? ""
        keywordField.stringValue = snippet?.keyword ?? ""
        textView.string = snippet?.text ?? initialText ?? ""
    }

    func show() {
        NSApp.activate(ignoringOtherApps: true)
        window.center()
        window.makeKeyAndOrderFront(nil)
        // A new snippet (even one from copied text) needs its name first; an edit is usually to the text.
        window.makeFirstResponder(isNew ? nameField : textView)
    }

    func close() {
        window.close()
    }

    private func buildContent() {
        let content = NSView()

        let nameLabel = Self.label("Name")
        let keywordLabel = Self.label("Keyword")
        let textLabel = Self.label("Snippet")
        nameField.placeholderString = "Address"
        keywordField.placeholderString = ";addr"
        keywordField.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
        let keywordHint = NSTextField(labelWithString: "Typed in any app, it is replaced by the snippet. Optional.")
        keywordHint.font = .systemFont(ofSize: 11)
        keywordHint.textColor = .secondaryLabelColor

        textView.isRichText = false
        textView.allowsUndo = true
        textView.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isAutomaticLinkDetectionEnabled = false
        textView.isVerticallyResizable = true
        textView.autoresizingMask = [.width]
        textView.textContainerInset = NSSize(width: 4, height: 6)
        let scroll = NSScrollView()
        scroll.documentView = textView
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder

        let insert = NSPopUpButton(frame: .zero, pullsDown: true)
        insert.addItem(withTitle: "Insert Placeholder")
        for (title, template) in PlaceholderRenderer.catalog {
            let item = NSMenuItem(title: "\(title)    \(template)", action: #selector(insertPlaceholder(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = template
            insert.menu?.addItem(item)
        }
        insert.controlSize = .small

        errorLabel.textColor = .systemRed
        errorLabel.font = .systemFont(ofSize: 12)
        errorLabel.isHidden = true

        let cancel = NSButton(title: "Cancel", target: self, action: #selector(cancelPressed))
        cancel.keyEquivalent = "\u{1b}"
        let saveButton = NSButton(title: "Save", target: self, action: #selector(savePressed))
        // Not plain Return: that is a new line in the snippet. EditorWindow handles ⌘S and ⌘Return.
        saveButton.bezelColor = .controlAccentColor
        saveButton.toolTip = "⌘S or ⌘Return"

        for view in [nameLabel, keywordLabel, textLabel, nameField, keywordField, keywordHint, insert, scroll, errorLabel, cancel, saveButton] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
        }
        let labelWidth: CGFloat = 64
        NSLayoutConstraint.activate([
            nameLabel.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            nameLabel.widthAnchor.constraint(equalToConstant: labelWidth),
            nameLabel.firstBaselineAnchor.constraint(equalTo: nameField.firstBaselineAnchor),
            nameField.topAnchor.constraint(equalTo: content.topAnchor, constant: 20),
            nameField.leadingAnchor.constraint(equalTo: nameLabel.trailingAnchor, constant: 8),
            nameField.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),

            keywordLabel.leadingAnchor.constraint(equalTo: nameLabel.leadingAnchor),
            keywordLabel.widthAnchor.constraint(equalToConstant: labelWidth),
            keywordLabel.firstBaselineAnchor.constraint(equalTo: keywordField.firstBaselineAnchor),
            keywordField.topAnchor.constraint(equalTo: nameField.bottomAnchor, constant: 12),
            keywordField.leadingAnchor.constraint(equalTo: nameField.leadingAnchor),
            keywordField.widthAnchor.constraint(equalToConstant: 160),
            keywordHint.leadingAnchor.constraint(equalTo: keywordField.trailingAnchor, constant: 10),
            keywordHint.centerYAnchor.constraint(equalTo: keywordField.centerYAnchor),
            keywordHint.trailingAnchor.constraint(lessThanOrEqualTo: content.trailingAnchor, constant: -20),

            textLabel.leadingAnchor.constraint(equalTo: nameLabel.leadingAnchor),
            textLabel.widthAnchor.constraint(equalToConstant: labelWidth),
            textLabel.topAnchor.constraint(equalTo: scroll.topAnchor, constant: 4),
            insert.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
            insert.topAnchor.constraint(equalTo: keywordField.bottomAnchor, constant: 14),
            scroll.topAnchor.constraint(equalTo: insert.bottomAnchor, constant: 6),
            scroll.leadingAnchor.constraint(equalTo: nameField.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
            scroll.bottomAnchor.constraint(equalTo: errorLabel.topAnchor, constant: -8),

            errorLabel.leadingAnchor.constraint(equalTo: nameField.leadingAnchor),
            errorLabel.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
            errorLabel.bottomAnchor.constraint(equalTo: saveButton.topAnchor, constant: -10),

            saveButton.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
            saveButton.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -16),
            saveButton.widthAnchor.constraint(greaterThanOrEqualToConstant: 80),
            cancel.trailingAnchor.constraint(equalTo: saveButton.leadingAnchor, constant: -8),
            cancel.centerYAnchor.constraint(equalTo: saveButton.centerYAnchor),
            cancel.widthAnchor.constraint(greaterThanOrEqualToConstant: 80),
        ])
        window.contentView = content
    }

    private static func label(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.alignment = .right
        label.textColor = .secondaryLabelColor
        return label
    }

    @objc private func insertPlaceholder(_ sender: NSMenuItem) {
        guard let template = sender.representedObject as? String else { return }
        window.makeFirstResponder(textView)
        textView.insertText(template, replacementRange: textView.selectedRange())
        // Leave the caret between the quotes of `name=""`.
        if template.hasSuffix("\"\"}") {
            let location = textView.selectedRange().location - 2
            textView.setSelectedRange(NSRange(location: location, length: 0))
        }
    }

    @objc private func savePressed() {
        commit()
    }

    @objc private func cancelPressed() {
        close()
    }

    private func commit() {
        let keyword = keywordField.stringValue.trimmingCharacters(in: .whitespaces)
        if let error = save(nameField.stringValue, keyword, textView.string) {
            errorLabel.stringValue = error
            errorLabel.isHidden = false
            NSSound.beep()
            return
        }
        close()
    }

    func windowWillClose(_ notification: Notification) {
        onClose?()
        // Give focus back to the app the user came from.
        DispatchQueue.main.async {
            if !NSApp.windows.contains(where: { $0.isVisible && $0.level == .normal }) {
                NSApp.hide(nil)
            }
        }
    }
}

/// ⌘S and ⌘Return save from anywhere in the window; Esc cancels even from the text view (where
/// it would otherwise open word completion).
final class EditorWindow: NSWindow {
    var onSave: (() -> Void)?
    var onCancel: (() -> Void)?

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if KeyShortcut.character("s", .command).matches(event) || KeyShortcut(.returnKey, .command).matches(event) {
            onSave?()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, KeyShortcut(.escape).matches(event),
           !((firstResponder as? NSTextView)?.hasMarkedText() ?? false) {
            onCancel?()
            return
        }
        super.sendEvent(event)
    }
}
