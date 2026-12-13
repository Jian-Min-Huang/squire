import AppKit
import Carbon.HIToolbox

/// Global shortcuts through Carbon's `RegisterEventHotKey`: the key press is taken before the
/// frontmost app sees it, and no permission is needed. Each feature registers its own.
@MainActor
final class HotkeyManager {
    nonisolated static let signature: OSType = 0x5351_5552 // 'SQUR'

    private var handlerRef: EventHandlerRef?
    private var registrations: [UInt32: (ref: EventHotKeyRef, action: () -> Void)] = [:]
    private var nextID: UInt32 = 1

    /// Registers `shortcut`. Returns `noErr`, or why it failed (`eventHotKeyExistsErr` when
    /// another app holds it).
    func register(_ shortcut: KeyShortcut, action: @escaping () -> Void) -> OSStatus {
        if handlerRef == nil {
            var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            let status = InstallEventHandler(
                GetEventDispatcherTarget(),
                hotkeyHandler,
                1,
                &eventType,
                Unmanaged.passUnretained(self).toOpaque(),
                &handlerRef
            )
            guard status == noErr else { return status }
        }
        let id = nextID
        nextID += 1
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
            UInt32(shortcut.keyCode),
            shortcut.carbonModifiers,
            EventHotKeyID(signature: Self.signature, id: id),
            GetEventDispatcherTarget(),
            0,
            &ref
        )
        if status == noErr, let ref {
            registrations[id] = (ref, action)
        }
        return status
    }

    func unregisterAll() {
        for registration in registrations.values {
            UnregisterEventHotKey(registration.ref)
        }
        registrations.removeAll()
    }

    fileprivate func handlePress(id: UInt32) {
        registrations[id]?.action()
    }

    /// Words a registration failure for the status menu.
    static func describe(_ status: OSStatus, for shortcut: KeyShortcut) -> String {
        status == OSStatus(eventHotKeyExistsErr)
            ? "\(shortcut.displayString) is already used by another app"
            : "could not register \(shortcut.displayString) (OSStatus \(status))"
    }
}

/// Carbon delivers hotkey events on the main thread's event loop.
private func hotkeyHandler(
    _ nextHandler: EventHandlerCallRef?,
    _ event: EventRef?,
    _ userData: UnsafeMutableRawPointer?
) -> OSStatus {
    guard let event, let userData else { return OSStatus(eventNotHandledErr) }
    var hotKeyID = EventHotKeyID()
    let status = GetEventParameter(
        event,
        EventParamName(kEventParamDirectObject),
        EventParamType(typeEventHotKeyID),
        nil,
        MemoryLayout<EventHotKeyID>.size,
        nil,
        &hotKeyID
    )
    guard status == noErr, hotKeyID.signature == HotkeyManager.signature else {
        return OSStatus(eventNotHandledErr)
    }
    let manager = Unmanaged<HotkeyManager>.fromOpaque(userData).takeUnretainedValue()
    let id = hotKeyID.id
    MainActor.assumeIsolated {
        manager.handlePress(id: id)
    }
    return noErr
}
