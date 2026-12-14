import AppKit
import SwiftUI
import FlickCore

struct SwitcherRow: Identifiable {
    /// The app's bundle id, or "wnd:<bundle id>#<window id>" for one more of its windows.
    let id: String
    let name: String
    let icon: NSImage
    let badge: String?
    /// The app's letter (AppKeys), shown on the app's first row.
    var key: String? = nil
    /// This row's window (full screen shows a marker).
    var isFullScreen: Bool = false
    /// What sets this window apart: Chrome profile and tab, a call, the window's title.
    var detail: String? = nil

    /// The app the row switches to.
    var appID: String { Self.window(from: id)?.bundleID ?? id }

    static func windowID(bundleID: String, window: CGWindowID) -> String { "wnd:\(bundleID)#\(window)" }

    static func window(from id: String) -> (bundleID: String, window: CGWindowID)? {
        guard id.hasPrefix("wnd:"), let hash = id.lastIndex(of: "#"),
              let wid = CGWindowID(id[id.index(after: hash)...]) else { return nil }
        return (String(id[id.index(id.startIndex, offsetBy: 4)..<hash]), wid)
    }
}

struct SuggestionRow: Identifiable {
    let id: String
    let title: String
    let detail: String
    let icon: NSImage
}

final class SwitcherModel: ObservableObject {
    @Published var rows: [SwitcherRow] = []
    @Published var selected = 0
    @Published var footer = ""
    /// Right-hand pane: workflow suggestions. Space selects/steps through them.
    @Published var suggestions: [SuggestionRow] = []
    /// When set, the highlighted item is this suggestion instead of a list row.
    @Published var suggestionSelected: Int?
}
