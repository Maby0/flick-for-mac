import AppKit
import ApplicationServices
import FlickCore

/// Opens WhatsApp chats through Accessibility (WhatsApp for Mac is a Catalyst app).
/// Layout, from a structure-only dump (2026-09-25): the chat list is the group
/// `#ChatListView_TableView`; each chat row's AXDescription is the chat's name, its
/// AXValue the last-message preview (never read), and AXPress opens it. The search field
/// is `#TokenizedSearchBar_TextView`. Only chat names are read.
enum WhatsAppDriver {
    static let bundleID = "net.whatsapp.WhatsApp"

    struct Chat {
        let name: String
        let element: AXUIElement
    }

    static var app: NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first
    }

    /// Chats currently loaded in the sidebar list (the recent ones), top to bottom.
    static func chats() -> [Chat] {
        guard let app, AXIsProcessTrusted(),
              let table = find(identifier: "ChatListView_TableView", in: app) else { return [] }
        let rows: [AXUIElement] = AX.attribute(table, kAXChildrenAttribute) ?? []
        return rows.compactMap { row in
            guard (AX.attribute(row, "AXIdentifier") as String?) != "ChatListView_chipButtonsCell",
                  let raw: String = AX.attribute(row, kAXDescriptionAttribute) else { return nil }
            let name = clean(raw)
            return name.isEmpty ? nil : Chat(name: name, element: row)
        }
    }

    /// Brings WhatsApp forward and opens the chat, fastest reliable way first: from the
    /// loaded list; else by phone number (whatsapp://send?phone=); else WhatsApp's search.
    static func open(chatNamed name: String, phone: String?) {
        if let app {
            app.activate()
            if let chat = chats().first(where: { $0.name == name }) {
                AXUIElementPerformAction(chat.element, kAXPressAction as CFString)
                Debug.log("go to: WhatsApp chat opened from list")
                return
            }
        }
        if let phone, let url = URL(string: "whatsapp://send?phone=\(phone)") {
            NSWorkspace.shared.open(url)
            Debug.log("go to: WhatsApp chat opened by phone link")
            return
        }
        search(name)
    }

    /// Types into WhatsApp's chat search, then opens the best matching result. If none
    /// matches clearly, the search stays open for the user to pick with the keyboard.
    static func search(_ text: String) {
        guard let app else {
            // Not running: launch it, then search once its window exists.
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return }
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { if Self.app != nil { search(text) } }
            return
        }
        app.activate()
        guard let field = find(identifier: "TokenizedSearchBar_TextView", in: app) else {
            return Debug.log("go to: WhatsApp search field not found")
        }
        // Focus the search field by pressing it. Never type unless it really has focus:
        // the first version typed blind, and the text landed in the open chat's message box.
        AXUIElementPerformAction(field, kAXPressAction as CFString)
        AXUIElementSetAttributeValue(field, kAXFocusedAttribute as CFString, kCFBooleanTrue)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            guard isFocused(field, in: app) else {
                return Debug.log("go to: WhatsApp search field didn't take focus; not typing")
            }
            AXUIElementSetAttributeValue(field, kAXValueAttribute as CFString, text as CFString)
            if (AX.attribute(field, kAXValueAttribute) as String?) != text {
                typeText(text) // safe: the field has focus
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
                let value: String = AX.attribute(field, kAXValueAttribute) ?? ""
                // Search results are their own list (#ChatListSearchView_ChatResult rows,
                // label = chat name) in front of the normal chat list. Message and
                // author results are separate rows and are ignored.
                let results = searchResults()
                let best = GoTo.rank(text, results.map { GoTo.Candidate(id: $0.name, title: $0.name, kind: "chat") })
                if let top = best.first, top.score >= 0.7,
                   let chat = results.first(where: { $0.name == top.candidate.id }) {
                    AXUIElementPerformAction(chat.element, kAXPressAction as CFString)
                    Debug.log("go to: WhatsApp chat opened via search (\(results.count) results)")
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { closeSearch(field: field) }
                } else {
                    Debug.log("go to: WhatsApp search left open (\(results.count) results, no clear match, "
                              + "field has text: \(value.isEmpty ? "no" : "yes"))")
                }
            }
        }
    }

    /// After opening a chat from search: clear the search (its ✕ button, else set the text
    /// empty; never keystrokes) so the normal chat list is back, then put the cursor in
    /// the open chat's message box so you can type straight away.
    private static func closeSearch(field: AXUIElement) {
        guard let app else { return }
        var how = "none"
        if let clear = clearButton(beside: field, in: app) {
            AXUIElementPerformAction(clear, kAXPressAction as CFString)
            how = "clear button"
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            let isEmpty = { ((AX.attribute(field, kAXValueAttribute) as String?) ?? "").isEmpty }
            if !isEmpty() {
                // Last resort: focus the field and, only once it's confirmed focused,
                // select all + delete. (Setting AXValue is ignored by this Catalyst field.)
                AXUIElementPerformAction(field, kAXPressAction as CFString)
                AXUIElementSetAttributeValue(field, kAXFocusedAttribute as CFString, kCFBooleanTrue)
                if isFocused(field, in: app) {
                    pressKey(0, flags: .maskCommand) // ⌘A
                    pressKey(51, flags: [])          // delete
                    how += " + select-all delete"
                } else {
                    how += " + field wouldn't focus"
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                let composer = findFirst(in: app) { el in
                    let role: String = AX.attribute(el, kAXRoleAttribute) ?? ""
                    let ident: String = AX.attribute(el, "AXIdentifier") ?? ""
                    return ident.hasPrefix("ChatBar") && (role == kAXTextAreaRole as String || role == kAXTextFieldRole as String)
                }
                if let composer { AXUIElementSetAttributeValue(composer, kAXFocusedAttribute as CFString, kCFBooleanTrue) }
                Debug.log("go to: WhatsApp search closed via \(how), empty=\(isEmpty()), message box focused=\(composer != nil)")
            }
        }
    }

    /// The search bar's ✕: by identifier if it still has one, else the button next to the
    /// field whose label mentions clear/delete/cancel (it loses its identifier once a chat
    /// is open, measured 2026-09-25). Only UI labels are read.
    private static func clearButton(beside field: AXUIElement, in app: NSRunningApplication) -> AXUIElement? {
        if let b = find(identifier: "TokenizedSearchBar_DeleteButton", in: app) { return b }
        guard let parent: AXUIElement = AX.attribute(field, kAXParentAttribute) else { return nil }
        let siblings: [AXUIElement] = AX.attribute(parent, kAXChildrenAttribute) ?? []
        return siblings.first { el in
            guard (AX.attribute(el, kAXRoleAttribute) as String?) == (kAXButtonRole as String) else { return false }
            let label = [kAXDescriptionAttribute, kAXTitleAttribute, kAXHelpAttribute]
                .compactMap { AX.attribute(el, $0) as String? }.joined(separator: " ").lowercased()
            return ["clear", "delete", "cancel"].contains { label.contains($0) }
        }
    }

    private static func pressKey(_ code: CGKeyCode, flags: CGEventFlags) {
        let src = CGEventSource(stateID: .hidSystemState)
        for down in [true, false] {
            guard let e = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: down) else { continue }
            e.flags = flags
            e.post(tap: .cghidEventTap)
        }
    }

    /// First element (breadth-first, bounded) matching `test`.
    private static func findFirst(in app: NSRunningApplication, where test: (AXUIElement) -> Bool) -> AXUIElement? {
        let root = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(root, 0.25)
        var queue: [(AXUIElement, Int)] = ((AX.attribute(root, kAXWindowsAttribute) as [AXUIElement]?) ?? []).map { ($0, 0) }
        var visited = 0
        while !queue.isEmpty, visited < 2500 {
            let (el, depth) = queue.removeFirst()
            visited += 1
            if test(el) { return el }
            if depth < 16 {
                queue += ((AX.attribute(el, kAXChildrenAttribute) as [AXUIElement]?) ?? []).map { ($0, depth + 1) }
            }
        }
        return nil
    }

    /// Puts the cursor in the open chat's message box (after the chat has loaded).
    static func focusComposer(after delay: TimeInterval = 0.5) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            guard let app else { return }
            let composer = findFirst(in: app) { el in
                let role: String = AX.attribute(el, kAXRoleAttribute) ?? ""
                let ident: String = AX.attribute(el, "AXIdentifier") ?? ""
                return ident.hasPrefix("ChatBar") && (role == kAXTextAreaRole as String || role == kAXTextFieldRole as String)
            }
            if let composer { AXUIElementSetAttributeValue(composer, kAXFocusedAttribute as CFString, kCFBooleanTrue) }
        }
    }

    /// Chat rows of WhatsApp's search results (names only).
    static func searchResults() -> [Chat] {
        guard let app else { return [] }
        return findAll(identifier: "ChatListSearchView_ChatResult", in: app).compactMap { el in
            guard (AX.attribute(el, kAXRoleAttribute) as String?) == (kAXButtonRole as String),
                  let raw: String = AX.attribute(el, kAXDescriptionAttribute) else { return nil }
            let name = clean(raw)
            return name.isEmpty ? nil : Chat(name: name, element: el)
        }
    }

    /// Whether `element` is the app's focused UI element (or inside it).
    private static func isFocused(_ element: AXUIElement, in app: NSRunningApplication) -> Bool {
        if (AX.attribute(element, kAXFocusedAttribute) as Bool?) == true { return true }
        let root = AXUIElementCreateApplication(app.processIdentifier)
        guard let focused: AXUIElement = AX.attribute(root, kAXFocusedUIElementAttribute) else { return false }
        var el: AXUIElement? = focused
        for _ in 0..<4 {
            guard let e = el else { return false }
            if CFEqual(e, element) { return true }
            el = AX.attribute(e, kAXParentAttribute)
        }
        return false
    }

    private static func typeText(_ text: String) {
        let src = CGEventSource(stateID: .hidSystemState)
        for scalar in text.unicodeScalars {
            var units = Array(String(scalar).utf16)
            for down in [true, false] {
                guard let e = CGEvent(keyboardEventSource: src, virtualKey: 0, keyDown: down) else { continue }
                e.keyboardSetUnicodeString(stringLength: units.count, unicodeString: &units)
                e.post(tap: .cghidEventTap)
            }
        }
    }

    /// Every element with this AXIdentifier (breadth-first, bounded).
    private static func findAll(identifier: String, in app: NSRunningApplication) -> [AXUIElement] {
        let root = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(root, 0.25)
        var queue: [(AXUIElement, Int)] = ((AX.attribute(root, kAXWindowsAttribute) as [AXUIElement]?) ?? []).map { ($0, 0) }
        var out: [AXUIElement] = []
        var visited = 0
        while !queue.isEmpty, visited < 2500 {
            let (el, depth) = queue.removeFirst()
            visited += 1
            if (AX.attribute(el, "AXIdentifier") as String?) == identifier { out.append(el); continue }
            if depth < 16 {
                queue += ((AX.attribute(el, kAXChildrenAttribute) as [AXUIElement]?) ?? []).map { ($0, depth + 1) }
            }
        }
        return out
    }

    /// Breadth-first search of the app's windows for an element with this AXIdentifier.
    private static func find(identifier: String, in app: NSRunningApplication) -> AXUIElement? {
        let root = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(root, 0.25)
        var queue: [(AXUIElement, Int)] = ((AX.attribute(root, kAXWindowsAttribute) as [AXUIElement]?) ?? []).map { ($0, 0) }
        var visited = 0
        while !queue.isEmpty, visited < 1500 {
            let (el, depth) = queue.removeFirst()
            visited += 1
            if (AX.attribute(el, "AXIdentifier") as String?) == identifier { return el }
            if depth < 16 {
                queue += ((AX.attribute(el, kAXChildrenAttribute) as [AXUIElement]?) ?? []).map { ($0, depth + 1) }
            }
        }
        return nil
    }

    /// WhatsApp prefixes some labels with direction marks (U+200E).
    private static func clean(_ s: String) -> String {
        s.replacingOccurrences(of: "\u{200E}", with: "").replacingOccurrences(of: "\u{200F}", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
