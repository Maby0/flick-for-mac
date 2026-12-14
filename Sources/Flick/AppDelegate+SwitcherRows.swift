import AppKit
import Carbon.HIToolbox
import FlickCore
import FlickMac

extension AppDelegate {
    private func icon(for r: Predictor.Row) -> NSImage {
        r.webApp.map(WebIcon.image) ?? iconCache[r.bundleID] ?? {
            let i = r.app?.icon ?? NSImage()
            iconCache[r.bundleID] = i
            return i
        }()
    }

    /// Every window is its own row: an app with several windows shows
    /// one row per window, same icon, with what sets it apart ("Work · Inbox – Gmail",
    /// "Video call with Alex"); they interleave with other apps by when you last used them.
    func currentRows() -> [SwitcherRow] {
        let appRows = predictor.rows()
        let front = NSWorkspace.shared.frontmostApplication
        // The app you're in: its windows other than the focused one. The cache's order isn't
        // reliably front to back, so ask which is focused (AX, ~1 ms; else the 1 s check's answer).
        let frontWindows = front.flatMap { f -> [AppWindowRef]? in
            guard f.bundleIdentifier != Bundle.main.bundleIdentifier, let ws = windowCache[f.processIdentifier] else { return nil }
            let focused = WindowList.focusedWindowID(of: f)
                ?? lastFocus.flatMap { $0.pid == f.processIdentifier ? $0.wid : nil }
            guard let focused else { return Array(ws.dropFirst()) }
            return ws.filter { $0.wid != focused }
        } ?? []
        let perApp: [[AppWindowRef]] = appRows.map { r in r.app.flatMap { windowCache[$0.processIdentifier] } ?? [] }
        let entries = WindowOrder.arrange(windows: perApp.map { $0.compactMap(\.wid) },
                                          front: frontWindows.compactMap(\.wid), recent: windowMRU,
                                          byRecency: config.listOrder != "predicted")
        var seenApp = Set<Int>()
        return entries.compactMap { e -> SwitcherRow? in
            if e.app < 0 {
                guard let f = front, let id = f.bundleIdentifier, let wid = e.window,
                      let w = frontWindows.first(where: { $0.wid == wid }) else { return nil }
                let icon = iconCache[id] ?? f.icon ?? NSImage()
                return SwitcherRow(id: SwitcherRow.windowID(bundleID: id, window: wid), name: f.localizedName ?? id,
                                   icon: icon, badge: nil, isFullScreen: w.space == .fullScreen,
                                   detail: WindowList.label(w, appName: f.localizedName ?? id) ?? "Another window")
            }
            let r = appRows[e.app]
            let first = seenApp.insert(e.app).inserted
            let window = e.window.flatMap { wid in perApp[e.app].first { $0.wid == wid } }
            // Told apart only when there's more than one (a lone window's title is noise).
            let detail = perApp[e.app].count < 2 ? nil
                : window.flatMap { WindowList.label($0, appName: r.name) } ?? "Another window"
            if first {
                // The app's own row (its most recent window, when it has several).
                return SwitcherRow(id: r.bundleID, name: r.name, icon: icon(for: r), badge: r.badge,
                                   key: predictor.appKeys[r.bundleID],
                                   isFullScreen: window.map { $0.space == .fullScreen }
                                       ?? r.app.map { fullScreenPIDs.contains($0.processIdentifier) } ?? false,
                                   detail: detail)
            }
            guard let wid = e.window else { return nil }
            return SwitcherRow(id: SwitcherRow.windowID(bundleID: r.bundleID, window: wid), name: r.name, icon: icon(for: r),
                               badge: nil, isFullScreen: window?.space == .fullScreen, detail: detail)
        }
    }

    /// A row was picked: an app (its last window), or one particular window.
    func confirmRow(_ id: String, rank: Int) {
        guard let (bundleID, wid) = SwitcherRow.window(from: id) else {
            return predictor.switchTo(id, rank: rank)
        }
        let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first
        let window = app.flatMap { windowCache[$0.processIdentifier]?.first { $0.wid == wid } }
            ?? AppWindowRef(element: nil, title: "", minimized: false, wid: wid, space: .otherDesktop)
        predictor.switchTo(bundleID, rank: rank, window: window)
    }

    func hotkeyPressed() {
        if panel.isVisible {
            panel.move(NSEvent.modifierFlags.contains(.shift) ? -1 : 1)
            return
        }
        let rows = currentRows()
        guard !rows.isEmpty else { return }
        showPanel(rows, select: 0)
    }

    /// A letter pressed in the panel: switch to its app wherever it sits in the list,
    /// or open it if it isn't running.
    func jump(toLetter letter: String) -> Bool {
        guard let id = predictor.appKeys.first(where: { $0.value == letter })?.key else { return false }
        Debug.log("letter \(letter) → \(id)")
        if let i = panel.appRowIndex(id) {
            // The app's rows: its most recent window first, then its other windows (for the
            // app you're in, only its other windows). The same letter again steps through them.
            if panel.isArmed {
                if panel.selectedAppID == id { panel.cycle(appID: id) } else { panel.select(i) }
            } else {
                panel.confirmSelection(index: i)
            }        } else if WebAppRule.isVirtual(id), predictor.hasWebTab(id) {
            panel.dismiss()
            predictor.switchTo(id, rank: panel.model.rows.count)
        } else if let rule = WebAppRule.rule(forVirtualID: id) {
            // No tab open for this site: open it in Chrome, like a letter opens an app
            // that isn't running.
            panel.dismiss()
            openWebApp(rule)
        } else if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
            panel.dismiss()
            let cfg = NSWorkspace.OpenConfiguration()
            cfg.activates = true
            NSWorkspace.shared.openApplication(at: url, configuration: cfg)
        } else {
            return false
        }
        return true
    }

    private func suggestionRows() -> [SuggestionRow] {
        guard config.suggestionsEnabled else { return [] }
        return suggestions.current.map { s in
            SuggestionRow(id: s.candidate.id, title: s.candidate.title, detail: s.candidate.detail,
                          icon: AppInfo.icon(s.candidate.appID))
        }
    }

    // MARK: ⌘Tab

    func handleCommandTab(_ event: CommandTabTap.Event) {
        switch event {
        case let .tab(shift):
            Debug.log("⌘Tab hotkey shift=\(shift) panelOpen=\(panel.isVisible)")
            commandTabPressed(shift: shift)
        case .release:
            // The panel confirms on ⌘ release itself; this covers a release it missed.
            if panel.isVisible, config.releaseToConfirm { panel.confirmSelection() }
        }
    }

    private func commandTabPressed(shift: Bool) {
        if panel.isVisible {
            panel.move(shift ? -1 : 1)
            return
        }
        let t0 = Date()
        let rows = currentRows()
        Debug.log(String(format: "⌘Tab: %d rows in %.1f ms, top=%@, windows %@", rows.count,
                         Date().timeIntervalSince(t0) * 1000, rows.first?.id ?? "-",
                         rows.filter { $0.detail != nil }.map { $0.id.replacingOccurrences(of: "wnd:", with: "") }
                            .joined(separator: " ")))
        guard !rows.isEmpty else { return }
        showPanel(rows, select: shift ? rows.count - 1 : 0)
    }

    /// Opens the panel with the keyboard taken at once; with release-to-switch on it
    /// stays invisible for `panelDelayMs`, so quick taps never show it.
    private func showPanel(_ rows: [SwitcherRow], select index: Int) {
        let delay = config.releaseToConfirm ? Double(max(0, config.panelDelayMs)) / 1000 : 0
        panel.show(rows: rows, footer: predictor.rankingSummary,
                   releaseModifier: config.releaseToConfirm ? modifierFlags : nil,
                   revealAfter: delay, suggestions: suggestionRows())
        panel.select(index)
    }
}
