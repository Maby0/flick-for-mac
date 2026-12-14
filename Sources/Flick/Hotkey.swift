import AppKit
import Carbon.HIToolbox

/// Global hotkey via Carbon's RegisterEventHotKey: no Accessibility or Input
/// Monitoring permission needed, and it fires again on each press while the
/// modifier stays held, which gives Cmd-Tab-style "tap again to move down".
final class Hotkey {
    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?
    private let id: UInt32
    private let action: () -> Void
    private static var nextID: UInt32 = 1

    /// Registered on the event *dispatcher* target, as AltTab does: it needs no
    /// Accessibility permission, and unlike an event tap it still fires while another
    /// app holds Secure Input. Each instance only answers to its own hotkey ID, so
    /// several can coexist (⌘Tab and ⌘⇧Tab).
    init?(keyCode: UInt32, carbonModifiers: UInt32, action: @escaping () -> Void) {
        self.id = Self.nextID
        Self.nextID += 1
        self.action = action
        let target = GetEventDispatcherTarget()
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let me = Unmanaged.passUnretained(self).toOpaque()
        let installed = InstallEventHandler(target, { _, event, userData in
            guard let userData else { return OSStatus(eventNotHandledErr) }
            let me = Unmanaged<Hotkey>.fromOpaque(userData).takeUnretainedValue()
            var hk = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &hk)
            guard hk.id == me.id else { return OSStatus(eventNotHandledErr) }
            me.action()
            return noErr
        }, 1, &spec, me, &handlerRef)
        guard installed == noErr else { return nil }

        let hotkeyID = EventHotKeyID(signature: OSType(0x5357_5443), id: id) // 'SWTC'
        let registered = RegisterEventHotKey(keyCode, carbonModifiers, hotkeyID, target, 0, &hotKeyRef)
        guard registered == noErr else { return nil }
    }

    deinit {
        if let hotKeyRef { UnregisterEventHotKey(hotKeyRef) }
        if let handlerRef { RemoveEventHandler(handlerRef) }
    }

    /// Maps a config modifier name to (Carbon mask, AppKit flag).
    static func modifier(named name: String) -> (carbon: UInt32, flags: NSEvent.ModifierFlags) {
        switch name.lowercased() {
        case "control", "ctrl": return (UInt32(controlKey), .control)
        case "command", "cmd": return (UInt32(cmdKey), .command)
        default: return (UInt32(optionKey), .option)
        }
    }

    static let space = UInt32(kVK_Space)
    static let tab = UInt32(kVK_Tab)
}
