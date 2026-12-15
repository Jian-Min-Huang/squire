import AppKit
@preconcurrency import ApplicationServices
import Carbon.HIToolbox
import CoreGraphics

/// The clipboard and simulated key presses, shared by every feature. Pasting into another app
/// (and expanding keywords) needs Accessibility.
///
/// Everything Squire puts on the clipboard carries `ownType`, so clipboard history can tell its
/// own copies apart. A paste that gives the clipboard back afterwards also carries the
/// nspasteboard.org transient marker, so no clipboard manager (Squire's included) records it.
@MainActor
enum PasteService {
    static let ownType = NSPasteboard.PasteboardType("com.jianminhuang.squire.own")
    static let transientType = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")
    /// Set as `eventSourceUserData` on posted key events, so Squire's own key monitor skips them.
    nonisolated static let eventMarker: Int64 = 0x5351_5552

    /// How long the frontmost app gets to read the clipboard before it is given back.
    private static let restoreDelay: Duration = .milliseconds(600)

    enum Content {
        case text(String)
        case image(png: Data)
        case files([URL])
    }

    /// Set by the app: called when Paste can't run, to ask for Accessibility.
    static var onPasteWithoutPermission: (() -> Void)?

    nonisolated static var canPaste: Bool {
        AXIsProcessTrusted()
    }

    static func promptAccessibility() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary
        AXIsProcessTrustedWithOptions(options)
    }

    /// Pastes `content` into the frontmost app once Squire's panel is gone. With
    /// `restoringClipboard`, the clipboard gets its previous contents back afterwards and the
    /// paste isn't recorded. `cursorBack` moves the caret that many characters left afterwards
    /// (a snippet's `{cursor}`).
    static func paste(_ content: Content, restoringClipboard: Bool = false, cursorBack: Int = 0) {
        perform(deleting: 0, content: content, restoringClipboard: restoringClipboard, cursorBack: cursorBack)
    }

    /// Replaces the `count` characters before the caret with `content`: deletes them with
    /// Backspace, pastes, and gives the clipboard back. For keyword expansion.
    static func replaceTyped(count: Int, with content: Content, cursorBack: Int = 0) {
        perform(deleting: count, content: content, restoringClipboard: true, cursorBack: cursorBack)
    }

    /// Puts `text` on the clipboard without pasting, for actions named Copy (the emoji picker's
    /// Copy Unicode). Clipboard history records it like any copy; no permission is needed.
    static func copy(_ text: String) {
        write(.text(text), transient: false)
    }

    // MARK: - Sequencing

    /// Each paste runs after the previous one has finished, so two quick expansions can't
    /// interleave their key presses or clipboard swaps.
    private static var queue: Task<Void, Never>?

    private static func perform(deleting count: Int, content: Content, restoringClipboard: Bool, cursorBack: Int) {
        let previous = queue
        queue = Task { @MainActor in
            await previous?.value
            for _ in 0..<count {
                postKey(UInt16(kVK_Delete))
            }
            if count > 0 {
                try? await Task.sleep(for: .milliseconds(30))
            }
            let saved = restoringClipboard ? snapshot() : nil
            write(content, transient: restoringClipboard)
            let changeCount = NSPasteboard.general.changeCount
            // Let the pasteboard settle and focus return to the target app.
            try? await Task.sleep(for: .milliseconds(50))
            postKey(UInt16(kVK_ANSI_V), flags: .maskCommand)
            if cursorBack > 0 {
                try? await Task.sleep(for: .milliseconds(80))
                for _ in 0..<cursorBack {
                    postKey(UInt16(kVK_LeftArrow))
                }
            }
            if let saved {
                try? await Task.sleep(for: restoreDelay)
                // Something copied in the meantime wins over the old contents.
                if NSPasteboard.general.changeCount == changeCount {
                    restore(saved)
                }
            }
        }
    }

    // MARK: - Pasteboard

    private static func write(_ content: Content, transient: Bool) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        let markers = transient ? [ownType, transientType] : [ownType]
        switch content {
        case .text(let text):
            pasteboard.declareTypes([.string] + markers, owner: nil)
            pasteboard.setString(text, forType: .string)
        case .image(let png):
            var types: [NSPasteboard.PasteboardType] = [.png]
            let tiff = NSImage(data: png)?.tiffRepresentation
            if tiff != nil { types.append(.tiff) }
            pasteboard.declareTypes(types + markers, owner: nil)
            pasteboard.setData(png, forType: .png)
            if let tiff { pasteboard.setData(tiff, forType: .tiff) }
        case .files(let urls):
            pasteboard.writeObjects(urls as [NSURL])
            pasteboard.addTypes(markers, owner: nil)
        }
        for marker in markers {
            pasteboard.setData(Data(), forType: marker)
        }
    }

    /// Every item on the clipboard with all its data, to put back after a transient paste.
    private static func snapshot() -> [[NSPasteboard.PasteboardType: Data]] {
        (NSPasteboard.general.pasteboardItems ?? []).map { item in
            var data: [NSPasteboard.PasteboardType: Data] = [:]
            for type in item.types {
                data[type] = item.data(forType: type)
            }
            return data
        }
    }

    private static func restore(_ items: [[NSPasteboard.PasteboardType: Data]]) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        let restored = items.enumerated().map { index, types in
            let item = NSPasteboardItem()
            for (type, data) in types {
                item.setData(data, forType: type)
            }
            // Already in the history from when it was first copied.
            if index == 0 {
                item.setData(Data(), forType: transientType)
                item.setData(Data(), forType: ownType)
            }
            return item
        }
        if !restored.isEmpty {
            pasteboard.writeObjects(restored)
        }
    }

    // MARK: - Key events

    private static func postKey(_ keyCode: UInt16, flags: CGEventFlags = []) {
        let source = CGEventSource(stateID: .hidSystemState)
        source?.userData = eventMarker
        guard let down = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false)
        else { return }
        // Explicit flags, so a modifier still held from typing the keyword doesn't leak in.
        down.flags = flags
        up.flags = flags
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }
}
