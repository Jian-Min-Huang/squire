import AppKit
import Carbon.HIToolbox
import VoiceCore

/// Voice input's toggle: one modifier key (Right Shift by default) pressed on its own, which
/// Carbon hotkeys can't register, so it is watched on the shared `KeyEventTap` (Accessibility).
/// Esc cancels a recording. Like the tap it only listens: both keys still reach the app in front.
@MainActor
final class VoiceHotkey {
    /// Presses closer together than this count once (a key bouncing, a double tap).
    private static let debounceInterval: CFAbsoluteTime = 0.4

    var key: HotkeyKey = VoiceSettings.defaults.hotkey
    var onToggle: (() -> Void)?
    var onCancel: (() -> Void)?

    private let tap: KeyEventTap
    private var lastToggle: CFAbsoluteTime = 0

    init(tap: KeyEventTap) {
        self.tap = tap
        tap.addObserver { [weak self] event in self?.handle(event) }
    }

    /// Whether the key is being watched; false without Accessibility.
    var isWatching: Bool { tap.isRunning }

    /// Starts the shared tap if needed. Returns false without Accessibility.
    @discardableResult
    func start() -> Bool {
        tap.start()
    }

    private func handle(_ event: KeyEventTap.Event) {
        switch event {
        case let .flagsChanged(keyCode, flags):
            // `flagsChanged` comes on release too; the key's flag is only set while it is down.
            guard keyCode == key.keyCode, flags.contains(key.flag) else { return }
            let now = CFAbsoluteTimeGetCurrent()
            guard now - lastToggle >= Self.debounceInterval else { return }
            lastToggle = now
            onToggle?()
        case let .keyDown(keyCode, _, _) where keyCode == UInt16(kVK_Escape):
            onCancel?()
        default:
            break
        }
    }
}

extension HotkeyKey {
    var keyCode: UInt16 {
        switch self {
        case .fn:           return UInt16(kVK_Function)
        case .rightCommand: return UInt16(kVK_RightCommand)
        case .rightOption:  return UInt16(kVK_RightOption)
        case .rightControl: return UInt16(kVK_RightControl)
        case .rightShift:   return UInt16(kVK_RightShift)
        }
    }

    /// Set while the key is down. Flags don't say which side, so it goes with `keyCode`.
    var flag: CGEventFlags {
        switch self {
        case .fn:           return .maskSecondaryFn
        case .rightCommand: return .maskCommand
        case .rightOption:  return .maskAlternate
        case .rightControl: return .maskControl
        case .rightShift:   return .maskShift
        }
    }
}
