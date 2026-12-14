import AppKit
import Carbon.HIToolbox
import FlickCore
import FlickMac

extension AppDelegate {
    func checkFocusedWindow() {
        guard AXIsProcessTrusted(), let app = NSWorkspace.shared.frontmostApplication,
              app.bundleIdentifier != Bundle.main.bundleIdentifier, !panel.isVisible,
              let wid = WindowList.focusedWindowID(of: app) else { return }
        defer { lastFocus = (app.processIdentifier, wid) }
        if windowMRU.first != wid {
            windowMRU.removeAll { $0 == wid }
            windowMRU.insert(wid, at: 0)
            if windowMRU.count > 300 { windowMRU.removeLast() }
        }
        // A new window within the same app (a call starting, the chat you went back to):
        // refresh its window list so the row appears straight away.
        if let last = lastFocus, last.pid == app.processIdentifier, last.wid != wid { refreshWindowCounts() }
    }

    func refreshWindowCounts() {
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let scan = WindowList.scan()
            let counts = scan.counts
            DispatchQueue.main.async {
                guard let self else { return }
                if scan.fullScreen != self.fullScreenPIDs {
                    let names = scan.fullScreen.compactMap { NSRunningApplication(processIdentifier: $0)?.bundleIdentifier }
                    Debug.log("full screen: \(names.isEmpty ? "none" : names.joined(separator: ", "))")
                }
                self.fullScreenPIDs = scan.fullScreen
                self.windowCounts = counts
                var byBundle: [String: Int] = [:]
                for app in NSWorkspace.shared.runningApplications {
                    if let id = app.bundleIdentifier, let n = counts[app.processIdentifier] { byBundle[id] = n }
                }
                self.predictor.windowCounts = byBundle
                self.refreshWindowCache(counts: counts)
            }
        }
    }

    /// Every regular app's windows (with titles), like AltTab keeps: the list must never
    /// depend on a slower lookup. Chrome profiles are filled in afterwards, in a second
    /// pass, so a slow AX walk of Chrome can't hold back its windows (2026-09-28: the
    /// other Chrome window was missing from ⌘Tab while that walk ran).
    private func refreshWindowCache(counts: [pid_t: Int]) {
        guard AXIsProcessTrusted(), !refreshingWindows else { return }
        refreshingWindows = true
        let apps = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && $0.bundleIdentifier != Bundle.main.bundleIdentifier && !$0.isTerminated
        }
        let known = chromeProfileCache
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let started = Date()
            var cache: [pid_t: [AppWindowRef]] = [:]
            var unknownChrome: [AppWindowRef] = []
            for app in apps {
                var windows = WindowList.windows(of: app, quiet: true, annotateChrome: false)
                if app.bundleIdentifier == ChromeProfiles.chromeID {
                    windows = windows.map { w in
                        guard let wid = w.wid, let p = known[wid] else { unknownChrome.append(w); return w }
                        var c = w
                        c.profile = p
                        return c
                    }
                }
                if !windows.isEmpty { cache[app.processIdentifier] = windows }
            }
            let took = Date().timeIntervalSince(started)
            if took > 0.5 { Debug.log(String(format: "window cache: slow refresh, %.1f s for %d apps", took, apps.count)) }
            // Windows that still exist (the WindowServer has them) but a slow or failed AX
            // answer left out stay in, so one busy moment can't drop a row (2026-09-28: the
            // list went 15 → 12 rows between two ⌘Tabs).
            let alive = Set(((CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]]) ?? [])
                .compactMap { $0[kCGWindowNumber as String] as? CGWindowID })
            DispatchQueue.main.async {
                guard let self else { return }
                var kept = 0
                for app in apps where !app.isTerminated {
                    let pid = app.processIdentifier
                    // Only when the app returned nothing (didn't answer): an answer is trusted,
                    // so windows it deliberately leaves out (overlays) don't linger.
                    guard (cache[pid] ?? []).isEmpty else { continue }
                    let fresh = Set<CGWindowID>()
                    let missing = (self.windowCache[pid] ?? []).filter { w in
                        guard let wid = w.wid else { return false }
                        return !fresh.contains(wid) && alive.contains(wid)
                    }
                    if !missing.isEmpty {
                        cache[pid, default: []] += missing
                        kept += missing.count
                    }
                }
                if kept > 0 { Debug.log("window cache: kept \(kept) windows a slow answer left out") }
                self.windowCache = cache
                self.refreshingWindows = false
                if !unknownChrome.isEmpty { self.annotateChromeProfiles(unknownChrome) }
            }
        }
    }

    /// Chrome profile per window (an AX walk each), remembered by window id.
    private func annotateChromeProfiles(_ windows: [AppWindowRef]) {
        guard !annotatingProfiles else { return }
        annotatingProfiles = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            var found: [CGWindowID: String] = [:]
            for w in windows {
                if let wid = w.wid, let p = ChromeProfiles.annotate(w).profile { found[wid] = p }
            }
            DispatchQueue.main.async {
                guard let self else { return }
                self.annotatingProfiles = false
                self.chromeProfileCache.merge(found) { _, new in new }
                // Put them on the cached windows now rather than at the next refresh.
                for (pid, ws) in self.windowCache {
                    self.windowCache[pid] = ws.map { w in
                        guard w.profile == nil, let wid = w.wid, let p = found[wid] else { return w }
                        var c = w
                        c.profile = p
                        return c
                    }
                }
            }
        }
    }
}
