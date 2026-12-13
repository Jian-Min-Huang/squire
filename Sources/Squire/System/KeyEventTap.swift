import AppKit
@preconcurrency import ApplicationServices
import CoreGraphics

/// A listen-only event tap on every key press and click in the session, shared by features that
/// watch typing: snippet keywords now, Voice's modifier-key toggle later. It only observes; events
/// always continue to their app. Needs Accessibility (the same permission as pasting); `start()`
/// fails until it is granted.
@MainActor
final class KeyEventTap {
    enum Event {
        /// `characters` is what the key types on the current keyboard layout (empty for arrows,
        /// function keys…).
        case keyDown(keyCode: UInt16, characters: String, flags: CGEventFlags)
        case flagsChanged(keyCode: UInt16, flags: CGEventFlags)
        case mouseDown
    }

    private var observers: [UUID: (Event) -> Void] = [:]
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?

    var isRunning: Bool { tap != nil }

    /// Adds an observer; keep the token to remove it.
    @discardableResult
    func addObserver(_ observer: @escaping (Event) -> Void) -> UUID {
        let token = UUID()
        observers[token] = observer
        return token
    }

    func removeObserver(_ token: UUID) {
        observers[token] = nil
    }

    /// Creates the tap if it isn't running. Returns false without Accessibility.
    @discardableResult
    func start() -> Bool {
        guard tap == nil else { return true }
        let types: [CGEventType] = [.keyDown, .flagsChanged, .leftMouseDown, .rightMouseDown, .otherMouseDown]
        let mask = types.reduce(CGEventMask(0)) { $0 | (1 << CGEventMask($1.rawValue)) }
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: mask,
            callback: keyEventTapCallback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return false }
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        self.tap = tap
        self.source = source
        return true
    }

    func stop() {
        if let source {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        tap = nil
        source = nil
    }

    /// macOS turns a tap off when a callback is slow or on some secure input; turn it back on.
    fileprivate func reenable() {
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: true)
        }
    }

    fileprivate func deliver(_ event: Event) {
        for observer in observers.values {
            observer(event)
        }
    }
}

/// Runs on the main run loop, where the tap's source was added.
private func keyEventTapCallback(
    proxy: CGEventTapProxy,
    type: CGEventType,
    event: CGEvent,
    userInfo: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    let passThrough = Unmanaged.passUnretained(event)
    guard let userInfo else { return passThrough }
    let tap = Unmanaged<KeyEventTap>.fromOpaque(userInfo).takeUnretainedValue()
    switch type {
    case .tapDisabledByTimeout, .tapDisabledByUserInput:
        MainActor.assumeIsolated { tap.reenable() }
        return passThrough
    default:
        break
    }
    // Key presses Squire posts itself (Backspace, Cmd+V) are not typing.
    if event.getIntegerValueField(.eventSourceUserData) == PasteService.eventMarker {
        return passThrough
    }
    let delivered: KeyEventTap.Event
    switch type {
    case .keyDown:
        var length = 0
        var buffer = [UniChar](repeating: 0, count: 8)
        event.keyboardGetUnicodeString(maxStringLength: buffer.count, actualStringLength: &length, unicodeString: &buffer)
        let characters = String(utf16CodeUnits: buffer, count: min(length, buffer.count))
        let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
        delivered = .keyDown(keyCode: keyCode, characters: characters, flags: event.flags)
    case .flagsChanged:
        let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
        delivered = .flagsChanged(keyCode: keyCode, flags: event.flags)
    case .leftMouseDown, .rightMouseDown, .otherMouseDown:
        delivered = .mouseDown
    default:
        return passThrough
    }
    MainActor.assumeIsolated { tap.deliver(delivered) }
    return passThrough
}
