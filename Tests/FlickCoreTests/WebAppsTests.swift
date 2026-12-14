import XCTest
@testable import FlickCore

final class WebAppsTests: XCTestCase {
    func testUnreadCountFromTitles() {
        XCTAssertEqual(WebApps.unreadCount(in: "(3) Feed | LinkedIn"), 3)
        XCTAssertEqual(WebApps.unreadCount(in: "Inbox (12) - me@gmail.com - Gmail"), 12)
        XCTAssertEqual(WebApps.unreadCount(in: "(99+) WhatsApp"), 99)
        XCTAssertEqual(WebApps.unreadCount(in: "Feed | LinkedIn"), 0)
        XCTAssertEqual(WebApps.unreadCount(in: "Notes (beta) (4) | Site"), 4)
        XCTAssertEqual(WebApps.unreadCount(in: "Call me (maybe"), 0)
    }

    func testParseRoundTripsSeparators() {
        let rs = String(WebApps.recordSeparator), us = String(WebApps.fieldSeparator)
        let out = "12\(us)3\(us)1\(us)1\(us)1\(us)https://www.linkedin.com/feed/\(us)(2) Feed | LinkedIn\(rs)"
            + "12\(us)5\(us)0\(us)2\(us)0\(us)https://mail.google.com/mail/u/0/\(us)Inbox (7)\ttab\(rs)"
        let tabs = WebApps.parse(out)
        XCTAssertEqual(tabs.count, 2)
        XCTAssertEqual(tabs[0], BrowserTab(windowID: 12, tabIndex: 3, url: "https://www.linkedin.com/feed/",
                                          title: "(2) Feed | LinkedIn", isActive: true, windowOrder: 1))
        XCTAssertFalse(tabs[1].isActive)
        XCTAssertFalse(tabs[1].windowVisible)
        XCTAssertTrue(tabs[0].windowVisible)
        XCTAssertEqual(tabs[1].windowOrder, 2)
        XCTAssertEqual(tabs[1].title, "Inbox (7)\ttab")
        XCTAssertTrue(WebApps.parse("").isEmpty)
    }

    func testMostRecentlyViewedTabWins() {
        let yt = WebAppSite.presets.first { $0.id == "youtube" }!.rule
        let a = BrowserTab(windowID: 1, tabIndex: 2, url: "https://www.youtube.com/watch?v=a", title: "(31) A - YouTube",
                           isActive: false, windowOrder: 1)
        let b = BrowserTab(windowID: 2, tabIndex: 5, url: "https://www.youtube.com/watch?v=b", title: "(31) B - YouTube",
                           isActive: true, windowOrder: 1)
        // b is showing in the front window: it's the one you looked at last.
        var recent = WebApps.updateRecent([:], tabs: [a, b], rules: [yt])
        XCTAssertEqual(WebApps.match([a, b], rules: [yt], recent: recent).first?.tab.url, b.url)

        // You move on to another site in that window: b stays the remembered one.
        let bHidden = BrowserTab(windowID: 2, tabIndex: 5, url: b.url, title: b.title, isActive: false, windowOrder: 1)
        recent = WebApps.updateRecent(recent, tabs: [a, bHidden], rules: [yt])
        XCTAssertEqual(WebApps.match([a, bHidden], rules: [yt], recent: recent).first?.tab.url, b.url)

        // Later you view a in the front window: now a wins.
        let aShown = BrowserTab(windowID: 1, tabIndex: 2, url: a.url, title: a.title, isActive: true, windowOrder: 1)
        recent = WebApps.updateRecent(recent, tabs: [aShown, bHidden], rules: [yt])
        XCTAssertEqual(WebApps.match([aShown, bHidden], rules: [yt], recent: recent).first?.tab.url, a.url)
    }

    func testTabsInHiddenWindowsLoseToVisibleOnes() {
        let yt = WebAppSite.presets.first { $0.id == "youtube" }!.rule
        let hidden = BrowserTab(windowID: 3, tabIndex: 1, url: "https://www.youtube.com/", title: "(31) YouTube",
                                isActive: true, windowOrder: 3, windowVisible: false)
        let shown = BrowserTab(windowID: 1, tabIndex: 7, url: "https://www.youtube.com/watch?v=x", title: "(31) X - YouTube",
                               isActive: false, windowOrder: 1, windowVisible: true)
        XCTAssertEqual(WebApps.match([hidden, shown], rules: [yt]).first?.tab.windowID, 1)
        XCTAssertEqual(WebApps.match([hidden], rules: [yt]).first?.tab.windowID, 3, "only tab: still reachable")
    }

    func testSiteUnreadIsTheHighestTab() {
        let tabs = [
            BrowserTab(windowID: 1, tabIndex: 1, url: "https://www.linkedin.com/in/someone", title: "Someone | LinkedIn"),
            BrowserTab(windowID: 2, tabIndex: 4, url: "https://www.linkedin.com/feed/", title: "(5) Feed | LinkedIn"),
            BrowserTab(windowID: 2, tabIndex: 1, url: "https://example.com", title: "(9) Not a web app"),
        ]
        let m = WebApps.match(tabs, rules: WebAppRule.builtIn)
        XCTAssertEqual(m.count, 1)
        XCTAssertEqual(m[0].id, "web:linkedin")
        XCTAssertEqual(m[0].unread, 5, "the site's count is its highest tab's")
    }

    func testUserSitesNormaliseAndDecode() throws {
        XCTAssertEqual(WebAppSite.normaliseHost("https://www.YouTube.com/feed/subscriptions"), "youtube.com")
        XCTAssertEqual(WebAppSite.normaliseHost("x.com"), "x.com")
        XCTAssertNil(WebAppSite.normaliseHost("youtube"))
        XCTAssertNil(WebAppSite.normaliseHost("bad host.com"))

        let site = try XCTUnwrap(WebAppSite.make(name: " YouTube ", host: "www.youtube.com", color: "#FF0033"))
        XCTAssertEqual(site.id, "youtube-com")
        XCTAssertEqual(site.glyph, "Y")
        XCTAssertEqual(site.rule.hosts, ["youtube.com"])
        XCTAssertEqual(site.rule.rgb.0, 1.0, accuracy: 0.001)

        // Old configs have no webApps key: the defaults (with stable ids) apply.
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("flick-\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: url) }
        try #"{"browserTabs":true}"#.write(to: url, atomically: true, encoding: .utf8)
        XCTAssertEqual(Config.load(from: url).webApps.map(\.id), ["linkedin", "gmail", "whatsapp-web"])

        // A minimal hand-written entry fills in glyph and colour.
        try #"{"webApps":[{"id":"yt","name":"yt","host":"youtube.com"}]}"#.write(to: url, atomically: true, encoding: .utf8)
        XCTAssertEqual(Config.load(from: url).webApps.first?.glyph, "Y")
    }

    func testHostMatchingIsExactNotSubstring() {
        XCTAssertTrue(WebApps.hostMatches("https://x.com/home", "x.com"))
        XCTAssertTrue(WebApps.hostMatches("https://www.x.com/notifications", "x.com"))
        XCTAssertTrue(WebApps.hostMatches("https://mobile.X.com/", "x.com"))
        XCTAssertFalse(WebApps.hostMatches("https://www.sponsorcx.com/how-sponsorship-works/", "x.com"))
        XCTAssertFalse(WebApps.hostMatches("https://x.com.example.org/", "x.com"))
        XCTAssertFalse(WebApps.hostMatches("https://example.org/?q=x.com", "x.com"))

        let x = WebAppSite.presets.first { $0.id == "x" }!.rule
        let tabs = [
            BrowserTab(windowID: 1, tabIndex: 1, url: "https://www.sponsorcx.com/guide/", title: "(2) Guide"),
            BrowserTab(windowID: 1, tabIndex: 2, url: "https://x.com/home", title: "(1) Home / X"),
        ]
        XCTAssertEqual(WebApps.match(tabs, rules: [x]).first?.tab.tabIndex, 2)
        XCTAssertEqual(WebApps.match(tabs, rules: [x]).first?.unread, 1, "sponsorcx's (2) doesn't count for X")
    }

    /// You were on your LinkedIn profile; the key opened a second tab at /feed
    /// because only feed tabs counted. Now any LinkedIn tab counts (the one you used last
    /// wins); /feed is where a new one opens. Sales Navigator stays separate.
    func testAnyTabOnTheSiteCountsExceptSeparateProducts() throws {
        let li = WebAppSite.presets.first { $0.id == "linkedin" }!.rule
        XCTAssertEqual(li.path, "/feed")
        XCTAssertEqual(li.openURL, "https://linkedin.com/feed")
        XCTAssertTrue(WebApps.pathMatches("https://www.linkedin.com/feed/update/urn:1", "/feed"))
        XCTAssertFalse(WebApps.pathMatches("https://www.linkedin.com/feedback", "/feed"))
        let profile = BrowserTab(windowID: 1, tabIndex: 1, url: "https://www.linkedin.com/in/sam-example/",
                                 title: "Sam Example | LinkedIn", isActive: true, windowOrder: 1)
        let feed = BrowserTab(windowID: 1, tabIndex: 2, url: "https://www.linkedin.com/feed/", title: "(3) Feed | LinkedIn")
        let sales = BrowserTab(windowID: 2, tabIndex: 1, url: "https://www.linkedin.com/sales/home", title: "(5) Sales Navigator")
        let recent = WebApps.updateRecent([:], tabs: [profile, feed, sales], rules: [li])
        XCTAssertEqual(recent["linkedin"]?.tabIndex, 1, "the profile tab counts as looking at LinkedIn")
        let m = try XCTUnwrap(WebApps.match([profile, feed, sales], rules: [li], recent: recent).first)
        XCTAssertEqual(m.tab.url, profile.url, "the key goes to the tab you used last, not a new feed tab")
        XCTAssertTrue(m.onPath)
        XCTAssertEqual(m.unread, 3, "Sales Navigator's (5) isn't LinkedIn's")
        // Only Sales Navigator open: no LinkedIn tab, so the key opens the feed.
        XCTAssertNil(WebApps.match([sales], rules: [li]).first)
        // With the Sales Navigator site added, its tabs are its own.
        let sn = WebAppSite.presets.first { $0.id == "sales-navigator" }!.rule
        let both = WebApps.match([profile, sales], rules: [li, sn])
        XCTAssertEqual(both.first { $0.rule.id == "sales-navigator" }?.tab.url, sales.url)
        XCTAssertEqual(both.first { $0.rule.id == "linkedin" }?.tab.url, profile.url)
    }

    func testAddressWithPage() throws {
        XCTAssertEqual(WebAppSite.normalisePath("https://www.linkedin.com/feed/?x=1"), "/feed")
        XCTAssertNil(WebAppSite.normalisePath("youtube.com"))
        XCTAssertNil(WebAppSite.normalisePath("youtube.com/"))
        let s = try XCTUnwrap(WebAppSite.make(name: "", host: "linkedin.com/sales", color: "#000000"))
        XCTAssertEqual(s.host, "linkedin.com")
        XCTAssertEqual(s.path, "/sales")
        XCTAssertEqual(s.id, "linkedin-com-sales")
    }

    /// 2026-11-02: the bundle ID change dropped Accessibility, so no window's profile could
    /// be read, and the Gmail and LinkedIn keys opened a new tab every time. Unknown isn't wrong.
    func testAWindowOfUnknownProfileStillCounts() throws {
        var site = WebAppSite.presets.first { $0.id == "gmail" }!
        site.profile = "Default"
        let gmail = site.rule
        let unknown = BrowserTab(windowID: 1, tabIndex: 7, url: "https://mail.google.com/mail/u/0/", title: "Inbox (3)",
                                 isActive: true, windowOrder: 1)
        let m = try XCTUnwrap(WebApps.match([unknown], rules: [gmail]).first)
        XCTAssertTrue(m.onPath, "an open tab that may be in the profile is used, not duplicated")
        XCTAssertEqual(WebApps.updateRecent([:], tabs: [unknown], rules: [gmail])["gmail"]?.tabIndex, 7)

        let known = BrowserTab(windowID: 2, tabIndex: 2, url: "https://mail.google.com/mail/u/1/", title: "Inbox",
                               windowOrder: 2, windowProfile: "Default")
        XCTAssertEqual(WebApps.match([unknown, known], rules: [gmail]).first?.tab.windowID, 2, "a known match beats an unknown")
    }

    func testSiteProfileTargetsOnlyThatProfilesTabs() throws {
        var site = WebAppSite.presets.first { $0.id == "youtube" }!
        site.profile = "Default"
        let yt = site.rule
        let work = BrowserTab(windowID: 2, tabIndex: 1, url: "https://www.youtube.com/", title: "(3) YouTube",
                              isActive: true, windowOrder: 1, windowProfile: "Profile 5")
        let mine = BrowserTab(windowID: 1, tabIndex: 3, url: "https://www.youtube.com/watch?v=a", title: "(3) A - YouTube",
                              windowOrder: 2, windowProfile: "Default")
        XCTAssertNil(WebApps.updateRecent([:], tabs: [work, mine], rules: [yt])["youtube"], "work profile doesn't count")
        let m = try XCTUnwrap(WebApps.match([work, mine], rules: [yt]).first)
        XCTAssertEqual(m.tab.windowID, 1)
        XCTAssertTrue(m.onPath)
        let onlyWork = try XCTUnwrap(WebApps.match([work], rules: [yt]).first)
        XCTAssertFalse(onlyWork.onPath, "no tab in the profile: open it there instead")
    }

    func testParseWindowRecords() {
        let rs = String(WebApps.recordSeparator), us = String(WebApps.fieldSeparator)
        let out = "W\(us)101\(us)1\(us)1\(us)0, 39, 1710, 1107\(rs)" + "W\(us)102\(us)2\(us)0\(us)8,39,1702,1107\(rs)"
            + "101\(us)1\(us)1\(us)1\(us)1\(us)https://www.youtube.com/\(us)YouTube\(rs)"
        XCTAssertEqual(WebApps.parseWindows(out), [
            .init(id: 101, order: 1, visible: true, bounds: [0, 39, 1710, 1107]),
            .init(id: 102, order: 2, visible: false, bounds: [8, 39, 1702, 1107]),
        ])
        XCTAssertEqual(WebApps.parse(out).count, 1, "window records don't parse as tabs")
    }
}
