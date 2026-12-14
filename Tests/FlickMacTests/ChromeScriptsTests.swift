import FlickCore
import XCTest
@testable import FlickMac

final class ChromeScriptsTests: XCTestCase {
    func testScriptsFilterByHostAndEscape() {
        let list = ChromeScripts.list(hosts: ["linkedin.com", "mail.google.com"])
        XCTAssertTrue(list.contains(#"u contains "://linkedin.com/" or u contains ".linkedin.com/""#))
        XCTAssertTrue(list.contains(#"u contains ".mail.google.com/""#))
        XCTAssertTrue(list.hasPrefix(#"if application id "com.google.Chrome" is not running then return """#))

        let tab = WebAppTab(rule: WebAppRule.builtIn[0],
                            tab: BrowserTab(windowID: 7, tabIndex: 2, url: #"https://x.com/a"b\c"#, title: ""),
                            unread: 1)
        let act = ChromeScripts.activate(tab)
        XCTAssertTrue(act.contains(#""https://x.com/a\"b\\c""#))
        XCTAssertTrue(act.contains(#"((id of w) as text) is "7""#), "Chrome window ids are text")
        XCTAssertTrue(act.contains("set visible of w to true"), "hidden windows are shown when targeted")
        XCTAssertTrue(list.contains("visible of every window"))
        XCTAssertTrue(list.contains("((item 1 of b) as text)"), "bounds items, not characters of the whole list")
    }


    func testActivateFallbackStaysOnThePage() {
        let li = WebAppSite.presets.first { $0.id == "linkedin" }!.rule
        let tab = WebAppTab(rule: li, tab: BrowserTab(windowID: 1, tabIndex: 1, url: "https://www.linkedin.com/feed/", title: ""),
                            unread: 0)
        let act = ChromeScripts.activate(tab)
        XCTAssertTrue(act.contains(#"u contains ".linkedin.com/feed""#))
        XCTAssertFalse(act.contains(#"u contains ".linkedin.com/""#), "no whole-site fallback when a page is set")
    }
}
