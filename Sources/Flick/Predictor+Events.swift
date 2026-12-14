import AppKit
import FlickCore

extension Predictor {
    // MARK: Events in

    func appActivated(_ app: NSRunningApplication) {
        guard var id = app.bundleIdentifier, id != ownBundleID else { return }
        // Chrome coming forward because a web-app row was picked counts as going to
        // that web app, not to Chrome.
        if let p = pendingPick, WebAppRule.isVirtual(p.bundleID), id == ChromeTabWatcher.chromeID {
            id = p.bundleID
        }
        record(to: id, pid: app.processIdentifier)
    }

    /// Logs and learns one switch. Called on app activation, and directly when a pick
    /// raises no activation (a web-app tab while Chrome is already in front).
    func record(to id: String, pid: pid_t?) {
        let from = mru.first
        guard from != id else { return }

        recompute() // make sure the logged prediction reflects the latest state
        let pick = pendingPick?.bundleID == id ? pendingPick : nil
        pendingPick = nil
        log.append(SwitchEvent(
            time: Date(), from: from, to: id,
            via: pick == nil ? .other : .switcher,
            predictedTop: from == nil ? nil : ranking.first?.bundleID,
            recencyTop: from == nil ? nil : recencyTop,
            rankOfPick: pick?.rank))

        habits.record(from: from, to: id)
        // Going to another window of the same app leaves you in that app, so the MRU
        // (which defines "where you are") keeps the app, not the `win:` id.
        touch(Self.realApp(id))
        recompute()
    }

    func appsChanged() {
        recompute()
    }

    /// Dock badge labels by bundle ID, from the badge reader.
    func updateBadges(_ labels: [String: String]) {
        badgeTracker.update(labels, now: Date())
        recompute()
    }

    /// Matched Chrome tabs from the watcher.
    func updateWebTabs(_ tabs: [WebAppTab]) {
        webTabs = Dictionary(tabs.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for tab in tabs {
            // First sighting is the baseline; a drop (read in Chrome directly) lowers it.
            webSeen[tab.id] = min(webSeen[tab.id] ?? tab.unread, tab.unread)
        }
        let labels = Dictionary(tabs.filter { $0.unread > 0 }.map { ($0.id, "\($0.unread)") },
                                uniquingKeysWith: { a, _ in a })
        webBadgeTracker.update(labels, now: Date())
        if !noticeLeftWebTab() { recompute() }
    }

    /// You went to a web app, then to another tab in Chrome: Chrome (that tab) becomes
    /// where you are, or where you were if you've since left Chrome. Returns whether it
    /// changed anything (it re-ranks if so).
    @discardableResult
    private func noticeLeftWebTab() -> Bool {
        let chrome = ChromeTabWatcher.chromeID
        guard let (i, id) = WebTabLeave.candidate(mru: mru, chromeID: chrome), let tab = webTabs[id] else { return false }
        if WebTabLeave.isShowing(tab.tab) {
            webShown.insert(id)
            return false
        }
        // Not yet seen showing (the poll after the pick hasn't landed): no opinion.
        guard webShown.remove(id) != nil else { return false }
        let app = NSRunningApplication.runningApplications(withBundleIdentifier: chrome).first
        if i == 0, NSWorkspace.shared.frontmostApplication?.bundleIdentifier == chrome {
            Debug.log("left \(id) for another Chrome tab")
            record(to: chrome, pid: app?.processIdentifier)
        } else {
            Debug.log("left \(id) for another Chrome tab before leaving Chrome")
            mru = WebTabLeave.replace(mru, at: i, chromeID: chrome)
            recompute()
        }
        return true
    }

    func hasWebTab(_ id: String) -> Bool { webTabs[id] != nil }

    /// Web apps whose unread count rose since you last looked (for suggestions).
    func freshWebApps() -> [(id: String, name: String, new: Int, total: Int)] {
        webTabs.values.compactMap { tab in
            let seen = webSeen[tab.id] ?? tab.unread
            guard tab.unread > seen else { return nil }
            return (tab.rule.id, tab.rule.name, tab.unread - seen, tab.unread)
        }
    }

    /// Sites were added/removed/edited: drop tabs of sites that no longer exist. The
    /// watcher re-reports the rest on its next poll.
    func webSitesChanged() {
        let ids = Set(WebAppRule.active.map(\.virtualID))
        webTabs = webTabs.filter { ids.contains($0.key) }
        recompute()
    }
}
