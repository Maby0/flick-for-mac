import Foundation

/// A website that behaves like an app: it shows an unread count in its tab title
/// ("(3) Feed | LinkedIn", "Inbox (12) - Gmail"), and Flick can offer the tab itself
/// as a row in the switcher. Rows use the virtual ID `web:<id>`.
public struct WebAppRule: Sendable, Equatable {
    public let id: String
    public let name: String
    /// URL substrings that identify the site's tabs.
    public let hosts: [String]
    /// Short glyph and brand colour for the row icon.
    public let glyph: String
    public let rgb: (Double, Double, Double)
    /// Offer the tab whenever it's open, not only when something new is unread.
    public let alwaysShow: Bool
    /// The page a new tab opens at, e.g. "/feed". Any tab on the site counts (your profile,
    /// messages…), except pages another site claims (see WebApps.belongs); 2026-09-28,
    /// after "/feed only" skipped an open profile tab and opened a second LinkedIn.
    public let path: String?
    /// Chrome profile folder ("Default", "Profile 5") the site belongs in: only tabs in that
    /// profile's windows are targets, and the site opens in that profile when none is.
    public let profile: String?

    public init(id: String, name: String, hosts: [String], glyph: String,
                rgb: (Double, Double, Double), alwaysShow: Bool = false, path: String? = nil,
                profile: String? = nil) {
        self.id = id
        self.name = name
        self.hosts = hosts
        self.glyph = glyph
        self.rgb = rgb
        self.alwaysShow = alwaysShow
        self.path = path
        self.profile = profile
    }

    /// Where to open the site when no suitable tab is open.
    public var openURL: String { "https://\(hosts.first ?? "")\(path ?? "/")" }

    public var virtualID: String { "web:\(id)" }

    public static func == (a: WebAppRule, b: WebAppRule) -> Bool {
        a.id == b.id && a.hosts == b.hosts && a.name == b.name && a.alwaysShow == b.alwaysShow
            && a.glyph == b.glyph && a.rgb == b.rgb && a.path == b.path && a.profile == b.profile
    }

    /// The user's current sites (from config), set by the app on launch and on change.
    nonisolated(unsafe) public static var active: [WebAppRule] = WebAppSite.defaults.map(\.rule)

    public static var builtIn: [WebAppRule] { WebAppSite.defaults.map(\.rule) }

    public static func rule(forVirtualID id: String) -> WebAppRule? {
        active.first { $0.virtualID == id }
    }

    public static func isVirtual(_ id: String) -> Bool { id.hasPrefix("web:") }
}

/// A web app as stored in config.json, editable in Settings → Web apps.
public struct WebAppSite: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var name: String
    public var host: String
    public var glyph: String
    /// "#RRGGBB"
    public var color: String
    public var alwaysShow: Bool
    /// Page to open at, e.g. "/feed" (see WebAppRule.path).
    public var path: String?
    /// Chrome profile folder to use (see WebAppRule.profile).
    public var profile: String?

    public init(id: String, name: String, host: String, glyph: String, color: String, alwaysShow: Bool = false,
                path: String? = nil, profile: String? = nil) {
        self.id = id
        self.name = name
        self.host = host
        self.glyph = glyph
        self.color = color
        self.alwaysShow = alwaysShow
        self.path = path
        self.profile = profile
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        host = try c.decode(String.self, forKey: .host)
        glyph = try c.decodeIfPresent(String.self, forKey: .glyph) ?? String(name.prefix(1)).uppercased()
        color = try c.decodeIfPresent(String.self, forKey: .color) ?? "#5B6B82"
        alwaysShow = try c.decodeIfPresent(Bool.self, forKey: .alwaysShow) ?? false
        path = try c.decodeIfPresent(String.self, forKey: .path)
        profile = try c.decodeIfPresent(String.self, forKey: .profile)
    }

    public var rule: WebAppRule {
        WebAppRule(id: id, name: name, hosts: [host], glyph: glyph, rgb: Self.rgb(color), alwaysShow: alwaysShow,
                   path: path, profile: profile)
    }

    /// A user-added site: host normalised ("https://www.YouTube.com/feed" → "youtube.com"),
    /// glyph from the name's first letter, id from the host.
    public static func make(name: String, host: String, color: String) -> WebAppSite? {
        guard let h = normaliseHost(host) else { return nil }
        let p = normalisePath(host)
        let n = name.trimmingCharacters(in: .whitespaces)
        let display = n.isEmpty ? h + (p ?? "") : n
        return WebAppSite(id: slug(h + (p ?? "")), name: display, host: h,
                          glyph: String(display.prefix(1)).uppercased(), color: color, path: p)
    }

    /// The page part of an address the user typed ("linkedin.com/feed/" → "/feed"); nil
    /// for none or "/".
    public static func normalisePath(_ input: String) -> String? {
        var s = input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let r = s.range(of: "://") { s = String(s[r.upperBound...]) }
        guard let slash = s.firstIndex(of: "/") else { return nil }
        var p = String(s[slash...])
        if let q = p.firstIndex(where: { $0 == "?" || $0 == "#" }) { p = String(p[..<q]) }
        while p.count > 1 && p.hasSuffix("/") { p.removeLast() }
        return p == "/" ? nil : p
    }

    public static func normaliseHost(_ input: String) -> String? {
        var s = input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let r = s.range(of: "://") { s = String(s[r.upperBound...]) }
        if let slash = s.firstIndex(of: "/") { s = String(s[..<slash]) }
        if s.hasPrefix("www.") { s.removeFirst(4) }
        guard s.contains("."), !s.hasPrefix("."), !s.hasSuffix("."),
              s.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "." || $0 == "-" }) else { return nil }
        return s
    }

    static func slug(_ host: String) -> String {
        host.replacingOccurrences(of: ".", with: "-").replacingOccurrences(of: "/", with: "-")
    }

    public static func rgb(_ hex: String) -> (Double, Double, Double) {
        let h = hex.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
        guard h.count == 6, let v = UInt32(h, radix: 16) else { return (0.36, 0.42, 0.51) }
        return (Double((v >> 16) & 0xFF) / 255, Double((v >> 8) & 0xFF) / 255, Double(v & 0xFF) / 255)
    }

    /// The sites a fresh install watches. Their ids are stable (App keys refer to them).
    public static let defaults: [WebAppSite] = [
        WebAppSite(id: "linkedin", name: "LinkedIn", host: "linkedin.com", glyph: "in", color: "#0A66C2", path: "/feed"),
        WebAppSite(id: "gmail", name: "Gmail", host: "mail.google.com", glyph: "M", color: "#EA4335"),
        WebAppSite(id: "whatsapp-web", name: "WhatsApp Web", host: "web.whatsapp.com", glyph: "W", color: "#25D366"),
    ]

    /// One-click additions in Settings. All show an unread count in the tab title.
    public static let presets: [WebAppSite] = defaults + [
        WebAppSite(id: "sales-navigator", name: "Sales Navigator", host: "linkedin.com", glyph: "SN", color: "#004182",
                   path: "/sales"),
        WebAppSite(id: "youtube", name: "YouTube", host: "youtube.com", glyph: "▶", color: "#FF0033"),
        WebAppSite(id: "x", name: "X", host: "x.com", glyph: "X", color: "#14171A"),
        WebAppSite(id: "slack-web", name: "Slack", host: "app.slack.com", glyph: "S", color: "#4A154B"),
        WebAppSite(id: "discord", name: "Discord", host: "discord.com", glyph: "D", color: "#5865F2"),
        WebAppSite(id: "messenger", name: "Messenger", host: "messenger.com", glyph: "m", color: "#0084FF"),
        WebAppSite(id: "outlook", name: "Outlook", host: "outlook.office.com", glyph: "O", color: "#0F6CBD"),
        WebAppSite(id: "instagram", name: "Instagram", host: "instagram.com", glyph: "IG", color: "#E1306C"),
        WebAppSite(id: "reddit", name: "Reddit", host: "reddit.com", glyph: "r", color: "#FF4500"),
    ]
}

/// One browser tab as reported by the browser.
public struct BrowserTab: Codable, Sendable, Equatable {
    public let windowID: Int
    public let tabIndex: Int
    public let url: String
    public let title: String
    /// It's the tab showing in its window.
    public let isActive: Bool
    /// The window's position front to back (1 = Chrome's front window).
    public let windowOrder: Int
    /// Chrome can hold invisible windows (not minimised, just not shown). A tab in one
    /// is only used when the site has no tab in a visible window (found 2026-09-26: the
    /// YouTube key went to a hidden window's tab).
    public let windowVisible: Bool
    /// The window's Chrome profile folder, when known (filled in on the Mac from the
    /// window's avatar; nil = unknown).
    public var windowProfile: String?

    public init(windowID: Int, tabIndex: Int, url: String, title: String,
                isActive: Bool = false, windowOrder: Int = 0, windowVisible: Bool = true, windowProfile: String? = nil) {
        self.windowID = windowID
        self.tabIndex = tabIndex
        self.url = url
        self.title = title
        self.isActive = isActive
        self.windowOrder = windowOrder
        self.windowVisible = windowVisible
        self.windowProfile = windowProfile
    }

    /// Same tab across polls: same window and address (its index can shift).
    public func isSameTab(as other: BrowserTab) -> Bool {
        windowID == other.windowID && url == other.url
    }
}

/// The tab chosen to represent a web app, with its unread count.
public struct WebAppTab: Sendable, Equatable {
    public let rule: WebAppRule
    public let tab: BrowserTab
    public let unread: Int
    /// The chosen tab is on the site's page and in its profile (true when neither is set).
    /// When false, the site should be opened (at its page, in its profile) instead.
    public var onPath: Bool = true

    public init(rule: WebAppRule, tab: BrowserTab, unread: Int, onPath: Bool = true) {
        self.rule = rule
        self.tab = tab
        self.unread = unread
        self.onPath = onPath
    }

    public var id: String { rule.virtualID }
}

public enum WebApps {
    /// Record and field separators in the browser script's output (ASCII RS / US), so
    /// titles containing tabs or newlines can't break parsing.
    public static let recordSeparator: Character = "\u{1E}"
    public static let fieldSeparator: Character = "\u{1F}"

    /// Unread count from a title: the first "(n)" or "(n+)" anywhere in it.
    public static func unreadCount(in title: String) -> Int {
        guard let open = title.firstIndex(of: "(") else { return 0 }
        var digits = ""
        var i = title.index(after: open)
        while i < title.endIndex, title[i].isASCII, title[i].isNumber {
            digits.append(title[i])
            i = title.index(after: i)
        }
        if i < title.endIndex, title[i] == "+" { i = title.index(after: i) }
        guard !digits.isEmpty, i < title.endIndex, title[i] == ")", let n = Int(digits) else {
            // "(" that wasn't a count, e.g. "Foo (beta)": look further along.
            return unreadCount(in: String(title[title.index(after: open)...]))
        }
        return n
    }

    /// A Chrome window as the list script reports it: id, front-to-back order, visibility
    /// and bounds (left, top, right, bottom). No titles.
    public struct ChromeWindow: Equatable, Sendable {
        public let id: Int
        public let order: Int
        public let visible: Bool
        public let bounds: [Int]
        public init(id: Int, order: Int, visible: Bool, bounds: [Int]) {
            self.id = id
            self.order = order
            self.visible = visible
            self.bounds = bounds
        }
    }

    /// Window records ("W" first field) from the list script output.
    public static func parseWindows(_ output: String) -> [ChromeWindow] {
        output.split(separator: recordSeparator).compactMap { record in
            let f = record.split(separator: fieldSeparator, omittingEmptySubsequences: false)
            guard f.count == 5, f[0] == "W", let id = Int(f[1]), let order = Int(f[2]) else { return nil }
            let b = f[4].split(separator: ",").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
            return ChromeWindow(id: id, order: order, visible: f[3] == "1", bounds: b)
        }
    }

    public static func parse(_ output: String) -> [BrowserTab] {
        output.split(separator: recordSeparator).compactMap { record in
            // windowID, tabIndex, isActive, windowOrder, windowVisible, url, title (title
            // last: it may contain anything but the separators).
            let f = record.split(separator: fieldSeparator, maxSplits: 6, omittingEmptySubsequences: false)
            guard f.count == 7, let w = Int(f[0]), let t = Int(f[1]), let o = Int(f[3]) else { return nil }
            return BrowserTab(windowID: w, tabIndex: t, url: String(f[5]), title: String(f[6]),
                              isActive: f[2] == "1", windowOrder: o, windowVisible: f[4] != "0")
        }
    }

    /// One tab per rule: the one with the most unread, else the first found.
    /// One entry per site. The tab it points at is the one you looked at most recently
    /// (`recent`, tracked across polls by `updateRecent`), else one that's showing in
    /// some window (front window first), else the first found. Its unread count is the
    /// site's highest, so notifications in any of its tabs still count.
    public static func match(_ tabs: [BrowserTab], rules: [WebAppRule],
                             recent: [String: BrowserTab] = [:]) -> [WebAppTab] {
        rules.compactMap { rule in
            let all = tabs.filter { belongs($0, to: rule, among: rules) }
            // Tabs in visible windows first; hidden-window tabs only if there's nothing else.
            let visible = all.filter(\.windowVisible)
            var hits = visible.isEmpty ? all : visible
            // With a profile (YouTube → your personal profile), only tabs in its windows. A
            // window we can't place (another Space, no Accessibility) may be in the profile,
            // so it's used when none is known to be: a duplicate tab is the worse miss.
            var onPath = !hits.isEmpty
            if let profile = rule.profile, onPath {
                let inProfile = hits.filter { $0.windowProfile == profile }
                let candidates = inProfile.isEmpty ? hits.filter { $0.windowProfile == nil } : inProfile
                onPath = !candidates.isEmpty
                if onPath { hits = candidates }
            }
            guard let first = hits.first else { return nil }
            let unread = all.map { unreadCount(in: $0.title) }.max() ?? 0
            let remembered = recent[rule.id].flatMap { r in hits.first { $0.isSameTab(as: r) } }
            let showing = hits.filter(\.isActive).min { $0.windowOrder < $1.windowOrder }
            return WebAppTab(rule: rule, tab: remembered ?? showing ?? first, unread: unread, onPath: onPath)
        }
    }

    /// Parts of a site that are separate products with their own tabs: never "LinkedIn"
    /// (Sales Navigator was the first bug: the LinkedIn key landed there).
    public static let separateAreas: [String: [String]] = [
        "linkedin.com": ["/sales", "/talent", "/learning"],
    ]

    /// A tab belongs to a site when it's on the site's host, and either on the site's own
    /// page (`path`) or not on a page another site claims (Sales Navigator's "/sales")
    /// or a separate product area. So LinkedIn = your profile, messages, the feed…
    /// Pages that are where a site opens, not a part of it: a site with one of these as
    /// its page covers the whole site. Any other page ("/sales", "/jobs") means just that part.
    public static let landingPages: [String: [String]] = [
        "linkedin.com": ["/feed"], "x.com": ["/home"], "twitter.com": ["/home"], "youtube.com": ["/feed/subscriptions"],
        "facebook.com": ["/home"], "reddit.com": ["/r/popular"],
    ]

    public static func belongs(_ tab: BrowserTab, to rule: WebAppRule, among rules: [WebAppRule]) -> Bool {
        guard let host = rule.hosts.first(where: { hostMatches(tab.url, $0) }) else { return false }
        if let path = rule.path {
            if pathMatches(tab.url, path) { return true }
            // A part of a site (Sales Navigator's "/sales"): only that part.
            guard landingPages[host.lowercased()]?.contains(path.lowercased()) == true else { return false }
        }
        // A path a site claims for itself, on this host (not this rule's own).
        let claimed = rules.filter { $0.id != rule.id && $0.hosts.contains { hostMatches(tab.url, $0) } }.compactMap(\.path)
        let separate = separateAreas[host.lowercased()] ?? []
        return !(claimed + separate).contains { pathMatches(tab.url, $0) }
    }

    /// Remembers, per site, the tab showing in Chrome's front window: the one you
    /// looked at last. Tabs that aren't in front leave the memory unchanged.
    public static func updateRecent(_ recent: [String: BrowserTab], tabs: [BrowserTab],
                                    rules: [WebAppRule]) -> [String: BrowserTab] {
        var out = recent
        for rule in rules {
            if let front = tabs.first(where: { tab in tab.isActive && tab.windowOrder == 1
                && belongs(tab, to: rule, among: rules)
                && (rule.profile.map { tab.windowProfile == nil || tab.windowProfile == $0 } ?? true) }) {
                out[rule.id] = front
            }
        }
        return out
    }

    /// True when the URL's path is `path` or below it ("/feed" matches "/feed/" and
    /// "/feed/update/…", not "/feedback").
    public static func pathMatches(_ url: String, _ path: String) -> Bool {
        guard let p = URL(string: url)?.path.lowercased() else { return false }
        let want = path.lowercased()
        return p == want || p.hasPrefix(want.hasSuffix("/") ? want : want + "/")
    }

    /// True when the URL's host is `host` or a subdomain of it. Substring matching
    /// sent "x.com" to sponsorcx.com (a real bug, 2026-09-25).
    public static func hostMatches(_ url: String, _ host: String) -> Bool {
        guard let h = URL(string: url)?.host?.lowercased() else { return false }
        let want = host.lowercased()
        return h == want || h.hasSuffix("." + want)
    }

}

/// You picked a web app (Gmail) in ⌘Tab, then moved to another tab in Chrome. Changing
/// tabs raises no app switch, so "where you were" stayed Gmail and the next ⌘Tab back
/// went to Gmail, not the tab you left. Once Chrome has been seen
/// showing the web app's tab, seeing it not showing means you moved on inside Chrome.
public enum WebTabLeave {
    /// The web-app entry ahead of Chrome in the recency list, if any: the one you might
    /// have left inside Chrome.
    public static func candidate(mru: [String], chromeID: String) -> (index: Int, id: String)? {
        for (i, id) in mru.enumerated() {
            if id == chromeID { return nil }
            if WebAppRule.isVirtual(id) { return (i, id) }
        }
        return nil
    }

    /// The recency list with that web app swapped for Chrome, in its place.
    public static func replace(_ mru: [String], at index: Int, chromeID: String) -> [String] {
        var out = mru
        out[index] = chromeID
        if let dup = out.indices.first(where: { $0 != index && out[$0] == chromeID }) { out.remove(at: dup) }
        return out
    }

    /// Its tab is the one showing in Chrome's front window.
    public static func isShowing(_ tab: BrowserTab) -> Bool {
        tab.isActive && tab.windowOrder == 1
    }
}
