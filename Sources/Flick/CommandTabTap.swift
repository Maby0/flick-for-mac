import AppKit
import Carbon.HIToolbox
import CoreGraphics

// Private CoreGraphics SPI, also used by AltTab: turns macOS's own symbolic hotkeys
// on and off for the login session. 1 = ⌘Tab, 2 = ⌘⇧Tab.
@_silgen_name("CGSSetSymbolicHotKeyEnabled")
private func CGSSetSymbolicHotKeyEnabled(_ hotKey: Int32, _ isEnabled: Bool) -> CGError
@_silgen_name("CGSIsSymbolicHotKeyEnabled")
private func CGSIsSymbolicHotKeyEnabled(_ hotKey: Int32) -> Bool

/// Takes over ⌘Tab the way AltTab does (github.com/lwouis/alt-tab-macos,
/// src/events/KeyboardEvents.swift):
///
/// 1. The Dock matches ⌘Tab in the WindowServer's symbolic-hotkey layer, ahead of any
///    app's hotkey, so the native ⌘Tab / ⌘⇧Tab are switched off first.
/// 2. ⌘Tab / ⌘⇧Tab are then ordinary Carbon hotkeys. These still fire while another
///    app holds Secure Input, which blocks key-downs to event taps.
/// 3. A listen-only event tap watches modifier changes to catch ⌘ being released.
///    Secure Input doesn't block `.flagsChanged`.
///
/// Safety: the native switcher is re-enabled on stop, on quit, on SIGTERM/SIGINT/
/// SIGHUP and crash signals, and at every launch before anything else.
final class CommandTabTap {
    enum Event { case tab(shift: Bool), release }

    private var hotkeys: [Hotkey] = []
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var watchdog: Timer?
    private let handler: (Event) -> Void

    /// `handler` runs on the main thread.
    init(handler: @escaping (Event) -> Void) {
        self.handler = handler
    }

    static func setNativeSwitcher(enabled: Bool) {
        _ = CGSSetSymbolicHotKeyEnabled(1, enabled)
        _ = CGSSetSymbolicHotKeyEnabled(2, enabled)
    }

    /// Returns false, with the native switcher left on, if the hotkeys can't be registered.
    func start() -> Bool {
        guard hotkeys.isEmpty else { return true }
        Self.setNativeSwitcher(enabled: false)
        let tabKey = UInt32(kVK_Tab)
        guard let next = Hotkey(keyCode: tabKey, carbonModifiers: UInt32(cmdKey),
                                action: { [weak self] in self?.handler(.tab(shift: false)) }),
              let prev = Hotkey(keyCode: tabKey, carbonModifiers: UInt32(cmdKey | shiftKey),
                                action: { [weak self] in self?.handler(.tab(shift: true)) })
        else {
            Self.setNativeSwitcher(enabled: true)
            return false
        }
        hotkeys = [next, prev]
        Self.installSafetyHandlers()
        startReleaseTap()

        // Other switchers (AltTab) turn the native switcher back on when they quit, and
        // macOS can disable a tap. Re-assert both every second.
        watchdog = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            self?.reassert()
        }
        return true
    }

    /// Without this tap (no Input Monitoring) a quick tap can't be detected before the
    /// panel appears, but the panel's own modifier handling still confirms on release.
    private func startReleaseTap() {
        let me = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                                          options: .listenOnly,
                                          eventsOfInterest: CGEventMask(1 << CGEventType.flagsChanged.rawValue),
                                          callback: { _, type, event, userInfo in
            if let userInfo {
                let me = Unmanaged<CommandTabTap>.fromOpaque(userInfo).takeUnretainedValue()
                me.handle(type: type, event: event)
            }
            return Unmanaged.passUnretained(event)
        }, userInfo: me) else {
            Debug.log("release tap unavailable; relying on the panel for ⌘ release")
            return
        }
        self.tap = tap
        let src = CFMachPortCreateRunLoopSource(nil, tap, 0)
        source = src
        CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    private func handle(type: CGEventType, event: CGEvent) {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
        case .flagsChanged where !event.flags.contains(.maskCommand):
            handler(.release)
        default:
            break
        }
    }

    private func reassert() {
        if let tap, !CGEvent.tapIsEnabled(tap: tap) { CGEvent.tapEnable(tap: tap, enable: true) }
        if CGSIsSymbolicHotKeyEnabled(1) || CGSIsSymbolicHotKeyEnabled(2) {
            Debug.log("native ⌘Tab was re-enabled by something else; taking it back")
            Self.setNativeSwitcher(enabled: false)
        }
    }

    /// Another switcher running at the same time fights over ⌘Tab.
    static var conflictingApp: String? {
        let known = ["com.lwouis.alt-tab-macos": "AltTab", "com.manytricks.Witch": "Witch",
                     "com.contextsformac.Contexts": "Contexts"]
        return NSWorkspace.shared.runningApplications.lazy
            .compactMap { $0.bundleIdentifier.flatMap { known[$0] } }.first
    }

    func stop() {
        watchdog?.invalidate()
        watchdog = nil
        hotkeys = []
        Self.setNativeSwitcher(enabled: true)
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        tap = nil
        source = nil
    }

    deinit { stop() }

    private static var safetyInstalled = false

    private static func installSafetyHandlers() {
        guard !safetyInstalled else { return }
        safetyInstalled = true
        for sig in [SIGTERM, SIGINT, SIGHUP, SIGQUIT, SIGABRT, SIGSEGV, SIGBUS, SIGILL, SIGTRAP] {
            signal(sig) { s in
                CommandTabTap.setNativeSwitcher(enabled: true)
                signal(s, SIG_DFL)
                raise(s)
            }
        }
    }
}
