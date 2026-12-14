import AppKit
import SwiftUI

@MainActor
final class SettingsWindowController {
    private(set) var window: NSWindow?
    private let model: SettingsModel
    private var refreshTimer: Timer?

    init(model: SettingsModel) {
        self.model = model
    }

    func show(pane: SettingsPane = .general) {
        if window == nil {
            let w = makeWindow(SettingsView(model: model, pane: pane))
            w.setFrameAutosaveName("SwitchSettings")
            window = w
        }
        model.refresh()
        // Called from the status-bar menu: wait until the menu has finished closing,
        // because activation requests made during menu tracking are dropped, which left
        // the window behind other apps on the first click. Then force it forward:
        // cooperative NSApp.activate() alone isn't enough for a menu-bar (accessory) app.
        DispatchQueue.main.async { [weak self] in
            guard let window = self?.window else { return }
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            window.orderFrontRegardless()
            Debug.log("settings: shown, key=\(window.isKeyWindow) active=\(NSApp.isActive)")
        }
        // Permissions change in System Settings while this is open; keep the pills live.
        refreshTimer?.invalidate()
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.window?.isVisible == true else { return }
                self.model.refreshStatus()
            }
        }
    }

    private func makeWindow(_ view: SettingsView) -> NSWindow {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 820, height: 600),
                         styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                         backing: .buffered, defer: false)
        w.title = "Flick Settings"
        w.titlebarAppearsTransparent = true
        w.titleVisibility = .hidden
        w.isReleasedWhenClosed = false
        w.contentView = NSHostingView(rootView: view)
        w.center()
        return w
    }

    /// Debug: `Flick --snapshot-settings <dir>` renders every pane (light and dark)
    /// to PNG without showing anything, so the design can be reviewed as images.
    static func snapshot(model: SettingsModel, to dir: URL) {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            for pane in SettingsPane.allCases {
                let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 820, height: 640),
                                 styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
                w.titlebarAppearsTransparent = true
                w.titleVisibility = .hidden
                w.appearance = NSAppearance(named: appearance)
                let host = NSHostingView(rootView: SettingsView(model: model, pane: pane))
                w.contentView = host
                w.setFrameOrigin(NSPoint(x: -20_000, y: -20_000)) // render off-screen
                w.orderFrontRegardless()
                RunLoop.current.run(until: Date().addingTimeInterval(0.6))
                host.layoutSubtreeIfNeeded()
                if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                    host.cacheDisplay(in: host.bounds, to: rep)
                    let suffix = appearance == .aqua ? "light" : "dark"
                    try? rep.representation(using: .png, properties: [:])?
                        .write(to: dir.appendingPathComponent("\(pane.rawValue)-\(suffix).png"))
                }
                w.orderOut(nil)
            }
        }
    }
}
