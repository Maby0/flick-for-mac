import AppKit
import SwiftUI
import FlickCore

extension SwitcherPanel {
    /// Debug: `Flick --snapshot-switcher <dir>` renders the panel with made-up rows and
    /// suggestions (light and dark) for design review.
    static func snapshot(to dir: URL) {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let icon = { (id: String) in AppInfo.icon(id) }
        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            let p = SwitcherPanel()
            p.model.rows = [
                SwitcherRow(id: "net.whatsapp.WhatsApp", name: "WhatsApp", icon: icon("net.whatsapp.WhatsApp"), badge: "3", key: "w",
                            detail: "Video call with Alex"),
                SwitcherRow(id: "com.google.Chrome", name: "Google Chrome", icon: icon("com.google.Chrome"), badge: nil, key: "i",
                            detail: "Work · Inbox (3) – Gmail"),
                SwitcherRow(id: "dev.warp.Warp-Stable", name: "Warp", icon: icon("dev.warp.Warp-Stable"), badge: nil, key: "u"),
                SwitcherRow(id: "wnd:com.google.Chrome#2", name: "Google Chrome", icon: icon("com.google.Chrome"), badge: nil,
                            detail: "Personal · YouTube"),
                SwitcherRow(id: "md.obsidian", name: "Obsidian", icon: icon("md.obsidian"), badge: nil, key: "n"),
                SwitcherRow(id: "com.apple.finder", name: "Finder", icon: icon("com.apple.finder"), badge: nil),
            ]
            p.model.footer = "most recent first"
            p.model.suggestions = [
                SuggestionRow(id: "a", title: "Reply to Alex Morgan", detail: "asked a question · 3 hours ago",
                              icon: icon("net.whatsapp.WhatsApp")),
                SuggestionRow(id: "b", title: "Open LinkedIn", detail: "2 new · 2 unread",
                              icon: AppInfo.icon("web:linkedin")),
            ]
            p.model.suggestionSelected = 0
            p.appearance = NSAppearance(named: appearance)
            p.setFrame(NSRect(x: -20_000, y: -20_000, width: p.totalWidth, height: p.contentHeight), display: false)
            p.orderFrontRegardless()
            RunLoop.current.run(until: Date().addingTimeInterval(0.5))
            guard let v = p.contentView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { continue }
            v.cacheDisplay(in: v.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?
                .write(to: dir.appendingPathComponent("switcher-\(appearance == .aqua ? "light" : "dark").png"))
            p.orderOut(nil)
        }
    }
}
