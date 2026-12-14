import AppKit
import Carbon.HIToolbox
import FlickCore
import FlickMac

extension AppDelegate {
    private var wantsCommandTab: Bool {
        config.hotkeyKey == "tab" && Hotkey.modifier(named: config.hotkeyModifier).flags == .command
    }

    func registerHotkey() {
        defer { Debug.log("shortcut: \(shortcutStatus) · \(Debug.permissions())") }
        hotkey = nil // unregister the old one first
        cmdTab?.stop()
        cmdTab = nil

        if wantsCommandTab {
            modifierFlags = .command
            let tap = CommandTabTap { [weak self] event in
                MainActor.assumeIsolated { self?.handleCommandTab(event) }
            }
            if tap.start() {
                cmdTab = tap
                updateCommandTabStatus()
                return
            }
            shortcutStatus = "⌘Tab couldn't be registered · using ⌥Space"
            registerCarbon(modifier: "option", key: Hotkey.space)
            return
        }

        let key = config.hotkeyKey == "tab" ? Hotkey.tab : Hotkey.space
        let ok = registerCarbon(modifier: config.hotkeyModifier, key: key)
        let symbol = ["control": "⌃", "command": "⌘"][config.hotkeyModifier] ?? "⌥"
        let name = "\(symbol)\(config.hotkeyKey == "tab" ? "Tab" : "Space")"
        shortcutStatus = ok ? name : "\(name) is taken by another app"
    }

    private func updateCommandTabStatus() {
        guard cmdTab != nil else { return }
        shortcutStatus = CommandTabTap.conflictingApp.map { "⌘Tab · quit \($0), it also wants ⌘Tab" }
            ?? "⌘Tab (replacing the macOS switcher)"
    }

    @discardableResult
    private func registerCarbon(modifier: String, key: UInt32) -> Bool {
        let mod = Hotkey.modifier(named: modifier)
        modifierFlags = mod.flags
        hotkey = Hotkey(keyCode: key, carbonModifiers: mod.carbon) { [weak self] in
            MainActor.assumeIsolated { self?.hotkeyPressed() }
        }
        return hotkey != nil
    }

    /// ⌥Space (or ⌃Space) for "Go to…", unless the switcher itself uses that shortcut.
    func registerGoToHotkey() {
        goToHotkey = nil
        guard config.goToEnabled else { return Debug.log("go to: disabled") }
        let clash = !wantsCommandTab && config.hotkeyKey == "space" && config.hotkeyModifier == config.goToModifier
        guard !clash else { return Debug.log("go to: shortcut clashes with the switcher; not registered") }
        let mod = Hotkey.modifier(named: config.goToModifier)
        goToHotkey = Hotkey(keyCode: Hotkey.space, carbonModifiers: mod.carbon) { [weak self] in
            MainActor.assumeIsolated { self?.goTo.toggle() }
        }
        Debug.log("go to: \(config.goToModifier)+space \(goToHotkey == nil ? "failed to register" : "registered")")
    }

    /// Called by the settings window after it saves.
    func apply(_ new: Config) {
        let shortcutChanged = new.hotkeyModifier != config.hotkeyModifier || new.hotkeyKey != config.hotkeyKey
        let goToChanged = shortcutChanged || new.goToEnabled != config.goToEnabled || new.goToModifier != config.goToModifier
        if new.browserTabs != config.browserTabs {
            if new.browserTabs { tabWatcher.start() } else { tabWatcher.stop() }
        }
        if new.webApps != config.webApps {
            WebAppRule.active = new.webApps.map(\.rule)
            tabWatcher.setRules(WebAppRule.active)
            predictor.webSitesChanged()
        }
        config = new
        if shortcutChanged { registerHotkey() }
        if goToChanged { registerGoToHotkey() }
        goTo.apply(new)
        suggestions.apply(new)
        predictor.apply(new)
    }
}
