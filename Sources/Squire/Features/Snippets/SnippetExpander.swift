import AppKit
import Carbon.HIToolbox
import SnippetCore

/// Spots snippet keywords as they are typed in any app, from the shared `KeyEventTap`.
///
/// It keeps the last characters typed and forgets them whenever the caret may have moved
/// elsewhere: a click, an arrow or Return, a ⌘/⌃ shortcut, another app coming to the front.
/// While an input method that isn't ASCII-capable is selected (Zhuyin, Pinyin), keys go into the
/// composition, not the document, so nothing is matched; keywords work in ABC.
@MainActor
final class SnippetExpander {
    /// Called with the keyword just typed; the caller replaces it.
    var onMatch: ((String) -> Void)?
    /// While true (Squire's own panel has focus), typing isn't watched.
    var shouldIgnore: () -> Bool = { false }

    private let tap: KeyEventTap
    private var token: UUID?
    private var buffer = KeywordBuffer()
    private var keywords: [String] = []
    private var inputIsASCII = SnippetExpander.currentInputIsASCII()
    private var observers: [NSObjectProtocol] = []

    init(tap: KeyEventTap) {
        self.tap = tap
        observers.append(DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.inputIsASCII = SnippetExpander.currentInputIsASCII()
                self?.buffer.reset()
            }
        })
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.buffer.reset() }
        })
    }

    /// Whether it is watching typing; false until enabled and the tap runs.
    var isWatching: Bool { token != nil && tap.isRunning }

    /// Starts or stops watching. Returns false when watching was wanted but the tap can't run
    /// (no Accessibility yet).
    @discardableResult
    func setEnabled(_ enabled: Bool) -> Bool {
        if enabled {
            if token == nil {
                token = tap.addObserver { [weak self] event in self?.handle(event) }
            }
            buffer.reset()
            return tap.start()
        }
        if let token {
            tap.removeObserver(token)
            self.token = nil
        }
        buffer.reset()
        return true
    }

    func setKeywords(_ keywords: [String]) {
        self.keywords = keywords
    }

    private func handle(_ event: KeyEventTap.Event) {
        switch event {
        case .mouseDown:
            buffer.reset()
        case .flagsChanged:
            break
        case let .keyDown(keyCode, characters, flags):
            guard !keywords.isEmpty else { return }
            if shouldIgnore() || flags.contains(.maskCommand) || flags.contains(.maskControl) {
                buffer.reset()
                return
            }
            if keyCode == UInt16(kVK_Delete) {
                buffer.deleteBackward()
                return
            }
            // Return, Tab, Esc, arrows and function keys type nothing (or a control character):
            // the caret has moved or the text was committed.
            let typesText = !characters.isEmpty && characters.unicodeScalars.allSatisfy { scalar in
                !CharacterSet.controlCharacters.contains(scalar) && !(0xF700...0xF8FF).contains(scalar.value)
            }
            guard inputIsASCII, typesText else {
                buffer.reset()
                return
            }
            buffer.append(characters)
            if let keyword = KeywordMatcher.match(buffer.text, keywords: keywords) {
                buffer.reset()
                onMatch?(keyword)
            }
        }
    }

    private static func currentInputIsASCII() -> Bool {
        guard let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
              let pointer = TISGetInputSourceProperty(source, kTISPropertyInputSourceIsASCIICapable)
        else { return true }
        return CFBooleanGetValue(Unmanaged<CFBoolean>.fromOpaque(pointer).takeUnretainedValue())
    }
}
