import AppKit
import ApplicationServices

/// One window of an app, for the panel's window sub-rows.
struct AppWindowRef {
    /// nil for windows on other Spaces, which Accessibility can't see.
    let element: AXUIElement?
    let title: String
    let minimized: Bool
    /// Chrome profile name, when Chrome has more than one profile.
    var profile: String? = nil
    /// WindowServer id: lets us focus it on any Space.
    var wid: CGWindowID? = nil
    var space: SkyLight.SpaceKind = .current
}

/// Lists and raises individual windows through the Accessibility API. Covers windows
/// on the current Space plus minimised ones. Windows on other Spaces / in full screen
/// aren't visible to public APIs (AltTab uses private ones), so they're left out.
enum WindowList {
    /// Windows front to back, so [0] is the one the app itself would bring forward:
    /// the current Space's windows from Accessibility (with titles), then the app's
    /// windows on other Spaces and in full screen, from the WindowServer.
    static func windows(of app: NSRunningApplication, quiet: Bool = false, annotateChrome: Bool = true) -> [AppWindowRef] {
        guard AXIsProcessTrusted() else { return [] }
        let root = AXUIElementCreateApplication(app.processIdentifier)
        // Background refreshes can wait longer: a busy Chrome misses 0.15 s.
        AXUIElementSetMessagingTimeout(root, quiet ? 0.5 : 0.15)
        let elements: [AXUIElement] = AX.attribute(root, kAXWindowsAttribute) ?? []
        var local: [AppWindowRef] = elements.compactMap { w in
            // Standard windows, plus large floating ones (a WhatsApp video call floats above
            // the chat window): skips palettes, sheets, tooltips and the like.
            guard Self.isSwitchable(w) else { return nil }
            let title: String = AX.attribute(w, kAXTitleAttribute) ?? ""
            let minimized: Bool = AX.attribute(w, kAXMinimizedAttribute) ?? false
            return AppWindowRef(element: w, title: title.isEmpty ? "Untitled window" : title, minimized: minimized,
                                wid: SkyLight.windowID(of: w))
        }
        if annotateChrome, app.bundleIdentifier == ChromeProfiles.chromeID { local = local.map(ChromeProfiles.annotate) }

        let known = Set(local.compactMap(\.wid))
        let remote = scan(pid: app.processIdentifier).windows
            .filter { $0.space != .current && !known.contains($0.wid) }
            .map { w in
                AppWindowRef(element: nil, title: w.space == .fullScreen ? "Full-screen window" : "On another desktop",
                             minimized: false, wid: w.wid, space: w.space)
            }
        if !quiet { Debug.log("windows of \(app.bundleIdentifier ?? "?"): \(local.count) here, "
                  + "\(remote.filter { $0.space == .fullScreen }.count) full screen, "
                  + "\(remote.filter { $0.space == .otherDesktop }.count) on other desktops") }
        return local + remote
    }

    /// What sets a window apart in the ⌘Tab list: Chrome's profile and tab ("Work · Inbox
    /// (3) - Gmail"), a call window's title, or the title, minus the app's own name.
    /// Shown on this Mac only; never logged or sent anywhere.
    static func label(_ w: AppWindowRef, appName: String) -> String? {
        var title = w.title.trimmingCharacters(in: .whitespaces)
        // Chrome: "Inbox (3) - Gmail - Google Chrome - Work" → "Inbox (3) - Gmail".
        for suffix in [" - Google Chrome", " — Google Chrome", " - \(appName)", " — \(appName)"] {
            if let r = title.range(of: suffix, options: .backwards) { title = String(title[..<r.lowerBound]) }
        }
        if ["Untitled window", appName, ""].contains(title) { title = "" }
        var parts: [String] = []
        if let p = w.profile { parts.append(p) }
        if !title.isEmpty { parts.append(title) }
        if w.minimized { parts.append("minimised") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// Floating or dialog windows count when they're at least this big.
    static let floatingMin = CGSize(width: 300, height: 200)

    static func isSwitchable(_ w: AXUIElement) -> Bool {
        let subrole: String = AX.attribute(w, kAXSubroleAttribute) ?? ""
        if subrole == kAXStandardWindowSubrole as String { return true }
        guard [kAXFloatingWindowSubrole as String, kAXDialogSubrole as String].contains(subrole) else { return false }
        var size = CGSize.zero
        if let v: AXValue = AX.attribute(w, kAXSizeAttribute) { AXValueGetValue(v, .cgSize, &size) }
        guard size.width >= floatingMin.width, size.height >= floatingMin.height else { return false }
        // Normal or floating level only: overlays far above (Wispr Flow's hub, layer 1000)
        // aren't windows you switch to.
        guard let wid = SkyLight.windowID(of: w),
              let info = (CGWindowListCopyWindowInfo([.optionIncludingWindow], wid) as? [[String: Any]])?.first,
              let layer = info[kCGWindowLayer as String] as? Int else { return true }
        return layer == 0 || layer == Int(CGWindowLevelForKey(.floatingWindow))
    }

    /// Brings one window to the front, on whatever Space it's on.
    static func raise(_ window: AppWindowRef, of app: NSRunningApplication) {
        if let element = window.element, window.minimized {
            AXUIElementSetAttributeValue(element, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        }
        if let wid = window.wid, window.element == nil {
            return raiseOnOtherSpace(wid: wid, app: app)
        }
        let focused = window.wid.map { SkyLight.focus(wid: $0, pid: app.processIdentifier) } ?? false
        guard let element = window.element else {
            if !focused { app.activate() }
            return
        }
        AXUIElementPerformAction(element, kAXRaiseAction as CFString)
        AXUIElementSetAttributeValue(element, kAXMainAttribute as CFString, kCFBooleanTrue)
        if !focused { app.activate() }
        // Some apps re-order their windows as they activate; raise once more after.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            AXUIElementPerformAction(element, kAXRaiseAction as CFString)
        }
    }

    /// AX elements found by brute force, by window id: they stay valid for the window's
    /// life, so the search runs once per window.
    private static var elementCache: [CGWindowID: AXUIElement] = [:]

    /// A window on another Space (full screen or another desktop). Measured 2026-09-25:
    /// fronting the process at the window id alone doesn't switch Space; AX-raising the
    /// window's element does (AltTab's path). Other-Space windows aren't in kAXWindows,
    /// so the element comes from a brute-force walk, cached per window.
    static func raiseOnOtherSpace(wid: CGWindowID, app: NSRunningApplication) {
        let target = Set(SkyLight.spaceIDs(of: wid))
        if NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier {
            NSApp.activate(ignoringOtherApps: true) // so fronting the app isn't a no-op
        }
        SkyLight.focus(wid: wid, pid: app.processIdentifier)
        let element = elementCache[wid] ?? SkyLight.axWindow(pid: app.processIdentifier, wid: wid)
        if let element {
            elementCache[wid] = element
            AXUIElementPerformAction(element, kAXRaiseAction as CFString)
            AXUIElementSetAttributeValue(element, kAXMainAttribute as CFString, kCFBooleanTrue)
        }
        app.activate()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
            let arrived = !SkyLight.currentSpaceIDs().isDisjoint(with: target)
            Debug.log("other-Space raise: \(element == nil ? "no AX element" : "AX raise"), "
                      + "\(arrived ? "arrived" : "still elsewhere") after 0.9 s")
        }
    }

    /// The window an app has focused right now, as a WindowServer id.
    static func focusedWindowID(of app: NSRunningApplication) -> CGWindowID? {
        let root = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(root, 0.1)
        guard let window: AXUIElement = AX.attribute(root, kAXFocusedWindowAttribute) else { return nil }
        return SkyLight.windowID(of: window)
    }

    struct ScannedWindow {
        let wid: CGWindowID
        let pid: pid_t
        let space: SkyLight.SpaceKind
        let area: CGFloat
    }

    struct Scan {
        var windows: [ScannedWindow] = []
        /// Real windows per process, on any Space.
        var counts: [pid_t: Int] = [:]
        /// Processes with a window on a full-screen Space.
        var fullScreen: Set<pid_t> = []
    }

    /// Real windows on every Space, from the WindowServer. "Real" = normal level, a
    /// usable size (Chrome alone has half a dozen toolbar/tab-strip helper windows,
    /// 40–180 pt tall), and on a Space; on a full-screen Space, only each app's largest
    /// window (the others there are its overlays). A few ms, so never on the ⌘Tab path.
    static func scan(pid onlyPID: pid_t? = nil) -> Scan {
        guard let info = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements],
                                                    kCGNullWindowID) as? [[String: Any]] else { return Scan() }
        let spaces = SkyLight.spaces()
        var candidates: [ScannedWindow] = []
        for w in info {
            // Normal level, or the floating level when big (call windows float).
            let layer = w[kCGWindowLayer as String] as? Int ?? -1
            let bounds = w[kCGWindowBounds as String] as? [String: CGFloat] ?? [:]
            let big = (bounds["Width"] ?? 0) >= floatingMin.width && (bounds["Height"] ?? 0) >= floatingMin.height
            guard layer == 0 || (layer == Int(CGWindowLevelForKey(.floatingWindow)) && big),
                  let pid = w[kCGWindowOwnerPID as String] as? pid_t, onlyPID == nil || pid == onlyPID,
                  let wid = w[kCGWindowNumber as String] as? CGWindowID,
                  let b = w[kCGWindowBounds as String] as? [String: CGFloat],
                  (b["Width"] ?? 0) >= 200, (b["Height"] ?? 0) >= 150,
                  ((w[kCGWindowAlpha as String] as? Double) ?? 1) > 0
            else { continue }
            // A window on no known Space is a hidden helper; on several, pick the first.
            guard let kind = SkyLight.spaceIDs(of: wid).lazy.compactMap({ spaces[$0] }).first else { continue }
            candidates.append(ScannedWindow(wid: wid, pid: pid, space: kind, area: (b["Width"] ?? 0) * (b["Height"] ?? 0)))
        }
        // Full-screen Spaces: each app's largest window, plus any other window at least a
        // quarter of its size (a call next to the chat); smaller ones there are overlays.
        var largest: [pid_t: Double] = [:]
        for w in candidates where w.space == .fullScreen { largest[w.pid] = max(largest[w.pid] ?? 0, Double(w.area)) }
        var out = Scan()
        for w in candidates where w.space != .fullScreen || Double(w.area) >= (largest[w.pid] ?? 0) / 4 {
            out.windows.append(w)
        }
        for w in out.windows {
            out.counts[w.pid, default: 0] += 1
            if w.space == .fullScreen { out.fullScreen.insert(w.pid) }
        }
        return out
    }
}

/// Chrome profiles and which one a window belongs to. Chrome has no API for it. Each
/// window's toolbar has a profile (avatar) button whose label is the profile's display label:
/// its custom name, or the Google first name when the profile uses the default name (e.g.
/// Default → "Sam", Profile 4 → "Sa", Profile 5 → "example.com").
/// Labels are matched **exactly** (a substring match took "Sa" inside "Sam", and a Gmail
/// tab's title for a profile). Page content (AXWebArea) is never searched.
enum ChromeProfiles {
    static let chromeID = "com.google.Chrome"

    struct Profile: Equatable {
        /// Folder name, what Chrome's --profile-directory takes ("Default", "Profile 5").
        let dir: String
        let name: String
        /// What the avatar button shows: the display label, plus "Work" (or the enterprise
        /// label) for a managed Google Workspace profile (Profile 5 shows "Work", measured).
        let labels: [String]
        /// Signed-in account, if any.
        let account: String
        var displayName: String { account.isEmpty ? name : "\(name) (\(account))" }
    }

    static func profiles() -> [Profile] {
        let url = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Google/Chrome/Local State")
        guard let data = try? Data(contentsOf: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let cache = (json["profile"] as? [String: Any])?["info_cache"] as? [String: [String: Any]]
        else { return [] }
        return cache.map { dir, info in
            let name = info["name"] as? String ?? dir
            let given = info["gaia_given_name"] as? String ?? ""
            let usesDefault = info["is_using_default_name"] as? Bool ?? false
            var labels = [usesDefault && !given.isEmpty ? given : name]
            if (info["is_managed"] as? Int ?? 0) == 1 {
                let enterprise = info["enterprise_label"] as? String ?? ""
                labels.append(enterprise.isEmpty ? "Work" : enterprise)
            }
            return Profile(dir: dir, name: name, labels: labels, account: info["user_name"] as? String ?? "")
        }.sorted { $0.dir < $1.dir }
    }

    /// Profile folder of a Chrome window, from its avatar button's exact label.
    static func profileDir(of window: AXUIElement, profiles: [Profile]) -> String? {
        // Label → profile, dropping any label shared by two profiles (no guessing).
        var owners: [String: Set<String>] = [:]
        for p in profiles { for l in p.labels { owners[l.lowercased(), default: []].insert(p.dir) } }
        let byLabel = owners.compactMapValues { $0.count == 1 ? $0.first : nil }
        var queue: [(AXUIElement, Int)] = [(window, 0)]
        var visited = 0
        while !queue.isEmpty, visited < 600 {
            let (el, depth) = queue.removeFirst()
            visited += 1
            let role: String = AX.attribute(el, kAXRoleAttribute) ?? ""
            if role == "AXWebArea" { continue }
            if role == kAXButtonRole as String || role == "AXMenuButton" || role == kAXPopUpButtonRole as String {
                for attr in [kAXDescriptionAttribute, kAXTitleAttribute] {
                    if let label: String = AX.attribute(el, attr),
                       let dir = byLabel[label.trimmingCharacters(in: .whitespaces).lowercased()] {
                        return dir
                    }
                }
            }
            if depth < 8 {
                let kids: [AXUIElement] = AX.attribute(el, kAXChildrenAttribute) ?? []
                queue += kids.map { ($0, depth + 1) }
            }
        }
        return nil
    }

    /// Profile tag for the windows list.
    static func annotate(_ window: AppWindowRef) -> AppWindowRef {
        let all = profiles()
        if let element = window.element { AXUIElementSetMessagingTimeout(element, 0.2) } // Chrome busy: give up fast
        guard all.count > 1, let element = window.element,
              let dir = profileDir(of: element, profiles: all) else { return window }
        var w = window
        w.profile = all.first { $0.dir == dir }?.name
        return w
    }

    /// Current-Space Chrome windows with their frames (top-left origin, like Chrome's own
    /// bounds), front to back.
    static func axWindows(pid: pid_t) -> [(element: AXUIElement, frame: CGRect)] {
        let root = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(root, 0.2)
        let windows: [AXUIElement] = AX.attribute(root, kAXWindowsAttribute) ?? []
        return windows.compactMap { w in
            var pos = CGPoint.zero, size = CGSize.zero
            guard let p: AXValue = AX.attribute(w, kAXPositionAttribute), let z: AXValue = AX.attribute(w, kAXSizeAttribute),
                  AXValueGetValue(p, .cgPoint, &pos), AXValueGetValue(z, .cgSize, &size) else { return nil }
            return (w, CGRect(origin: pos, size: size))
        }
    }
}
