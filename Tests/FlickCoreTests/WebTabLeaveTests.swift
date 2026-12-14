import XCTest
@testable import FlickCore

final class WebTabLeaveTests: XCTestCase {
    let chrome = "com.google.Chrome"

    func testGmailAheadOfChromeIsTheCandidate() {
        let mru = ["dev.warp.Warp-Stable", "web:gmail", chrome, "com.tinyspeck.slackmacgap"]
        XCTAssertEqual(WebTabLeave.candidate(mru: mru, chromeID: chrome)?.index, 1)
        XCTAssertEqual(WebTabLeave.candidate(mru: mru, chromeID: chrome)?.id, "web:gmail")
    }

    func testChromeMoreRecentMeansNoCandidate() {
        // You came back to Chrome itself after Gmail: Gmail's entry is history, not stale.
        XCTAssertNil(WebTabLeave.candidate(mru: ["dev.warp.Warp-Stable", chrome, "web:gmail"], chromeID: chrome))
    }

    func testReplaceSwapsInPlaceAndDropsOlderChrome() {
        let mru = ["dev.warp.Warp-Stable", "web:gmail", "com.apple.Notes", chrome]
        XCTAssertEqual(WebTabLeave.replace(mru, at: 1, chromeID: chrome),
                       ["dev.warp.Warp-Stable", chrome, "com.apple.Notes"])
    }

    func testShowingNeedsFrontWindowAndActiveTab() {
        XCTAssertTrue(WebTabLeave.isShowing(BrowserTab(windowID: 1, tabIndex: 2, url: "https://mail.google.com/", title: "Inbox", isActive: true, windowOrder: 1)))
        XCTAssertFalse(WebTabLeave.isShowing(BrowserTab(windowID: 1, tabIndex: 2, url: "https://mail.google.com/", title: "Inbox", isActive: false, windowOrder: 1)))
        XCTAssertFalse(WebTabLeave.isShowing(BrowserTab(windowID: 2, tabIndex: 1, url: "https://mail.google.com/", title: "Inbox", isActive: true, windowOrder: 2)))
    }
}
