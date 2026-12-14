import AppKit
import Carbon.HIToolbox
import FlickCore
import FlickMac

extension AppDelegate {
    // MARK: Menu bar

    func setUpStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = NSImage(systemSymbolName: "arrow.left.arrow.right.square", accessibilityDescription: "Flick")
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        menu.addItem(disabled("Flick · \(shortcutStatus)"))
        menu.addItem(.separator())

        let s = Stats.compute(log.readAll())
        if s.scored == 0 {
            menu.addItem(disabled("No switches scored yet"))
        } else {
            menu.addItem(disabled(String(format: "Next-app accuracy: %.0f%% (Cmd-Tab order: %.0f%%)",
                                         s.predictedAccuracy * 100, s.recencyAccuracy * 100)))
            menu.addItem(disabled("over \(s.scored) switches"))
        }
        if s.switcherPicks > 0 {
            menu.addItem(disabled("Panel: top suggestion picked \(s.switcherTopPicks) of \(s.switcherPicks)"))
        }
        if !AXIsProcessTrusted() {
            menu.addItem(item("Grant Accessibility (badges, titles)…", #selector(openAccessibility)))
        }
        menu.addItem(.separator())
        menu.addItem(item("Settings…", #selector(openSettings), key: ","))
        menu.addItem(item("Import app history…", #selector(importHistory)))
        menu.addItem(item("Open config file…", #selector(openConfig)))
        menu.addItem(item("Open event log", #selector(openLog)))
        menu.addItem(.separator())
        menu.addItem(item("Quit Flick", #selector(NSApplication.terminate(_:)), key: "q"))
    }

    private func disabled(_ title: String) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        i.isEnabled = false
        return i
    }

    private func item(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
        i.target = action == #selector(NSApplication.terminate(_:)) ? NSApp : self
        return i
    }

    @objc private func openAccessibility() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    @objc private func openSettings() {
        settings.show()
    }

    @objc private func importHistory() {
        importFlow.start()
    }

    @objc private func openConfig() {
        let url = Config.defaultURL
        if !FileManager.default.fileExists(atPath: url.path) {
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let template = """
            {
              "hotkeyModifier": "option",
              "releaseToConfirm": true
            }

            """
            try? template.write(to: url, atomically: true, encoding: .utf8)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        }
        NSWorkspace.shared.open(url)
    }

    @objc private func openLog() {
        NSWorkspace.shared.activateFileViewerSelecting([log.url])
    }
}
