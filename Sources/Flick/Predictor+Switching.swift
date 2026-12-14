import AppKit
import FlickCore

extension Predictor {
    // MARK: Switching

    func switchTo(_ bundleID: String, rank: Int, window: AppWindowRef? = nil) {
        if Self.isOtherWindow(bundleID) {
            let real = Self.realApp(bundleID)
            guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: real).first else { return }
            pendingPick = (bundleID, rank)
            // The window you were in before this one: [0] is the one in front now.
            if let target = window ?? WindowList.windows(of: app).dropFirst().first {
                WindowList.raise(target, of: app)
                Debug.log("other window of \(real)")
            }
            // Same app, so no activation event: log it here.
            record(to: bundleID, pid: app.processIdentifier)
            return
        }
        if WebAppRule.isVirtual(bundleID) {
            guard let tab = webTabs[bundleID] else { return }
            // Only tabs on other pages of the site (LinkedIn open on Sales Navigator, key
            // set to the feed): open the page instead of taking over that tab.
            guard tab.onPath else {
                openWebPage?(tab.rule)
                return
            }
            pendingPick = (bundleID, rank)
            webSeen[bundleID] = tab.unread // looked at: hide until something new arrives
            // Already showing in Chrome's front window: the poll won't report a change.
            if WebTabLeave.isShowing(tab.tab) { webShown.insert(bundleID) } else { webShown.remove(bundleID) }
            let chromeWasFront = NSWorkspace.shared.frontmostApplication?.bundleIdentifier == ChromeTabWatcher.chromeID
            _ = activateWebTab?(tab)
            // Already in Chrome: changing tabs raises no app activation, so log it here.
            if chromeWasFront { record(to: bundleID, pid: nil) }
            return
        }
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first else { return }
        pendingPick = (bundleID, rank)
        // Going from a web-app tab back to Chrome itself raises no activation either.
        if NSWorkspace.shared.frontmostApplication?.bundleIdentifier == bundleID {
            record(to: bundleID, pid: app.processIdentifier)
        }
        if let window {
            WindowList.raise(window, of: app)
            Debug.log("raise window of \(bundleID)")
            return
        }
        // Back to the window you left, if it's on another Space: macOS's own activation
        // would bring the app's window on this Space instead (e.g. full screen → Warp → Chrome
        // landed in Chrome's normal window, not the full-screen one).
        if let wid = lastWindow[bundleID] {
            let here = SkyLight.currentSpaceIDs()
            let spaces = Set(SkyLight.spaceIDs(of: wid))
            if !spaces.isEmpty, spaces.isDisjoint(with: here) {
                Debug.log("back to \(bundleID)'s last window on another Space")
                WindowList.raiseOnOtherSpace(wid: wid, app: app)
                return
            }
        }
        if app.isHidden { app.unhide() }
        let accepted = app.activate(options: [.activateAllWindows])
        Debug.log("activate \(bundleID): accepted=\(accepted)")

        // macOS can decline activation requests from a background app. If it did,
        // fall back to the Dock-click path, which is always honoured.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
            Debug.log("after 200 ms frontmost=\(front ?? "-")")
            guard front != bundleID, let url = app.bundleURL else { return }
            let cfg = NSWorkspace.OpenConfiguration()
            cfg.activates = true
            NSWorkspace.shared.openApplication(at: url, configuration: cfg)
        }
    }
}
