import XCTest
@testable import FlickCore

final class WindowOrderTests: XCTestCase {
    typealias E = WindowOrder.Entry

    /// In a WhatsApp call (window 1); before that the chat (2), then Chrome A (10), Warp (20),
    /// Chrome B (11). ⌘Tab once should go to the chat.
    func testCallAndChatInterleaveByUse() {
        let apps: [[UInt32]] = [[10, 11], [20]] // ranked rows: Chrome, Warp (WhatsApp is front)
        let out = WindowOrder.arrange(windows: apps, front: [2], recent: [1, 2, 10, 20, 11], byRecency: true)
        XCTAssertEqual(out, [E(app: -1, window: 2), E(app: 0, window: 10), E(app: 1, window: nil), E(app: 0, window: 11)])
    }

    func testSingleWindowAndWindowlessAppsStayPlainRows() {
        let out = WindowOrder.arrange(windows: [[], [5]], front: [], recent: [5], byRecency: true)
        XCTAssertEqual(out, [E(app: 0, window: nil), E(app: 1, window: nil)])
    }

    /// Rows with no data (a web-app tab) don't block placement further down.
    func testRowsWithoutDataAreTransparent() {
        let apps: [[UInt32]] = [[10], [], [30, 31]]
        let out = WindowOrder.arrange(windows: apps, front: [], recent: [10, 30, 31], byRecency: true)
        XCTAssertEqual(out, [E(app: 0, window: nil), E(app: 1, window: nil), E(app: 2, window: 30), E(app: 2, window: 31)])
    }

    /// An app's other window never lands above its own most recent window.
    func testNeverAboveItsOwnApp() {
        let apps: [[UInt32]] = [[10], [20, 21]]
        let out = WindowOrder.arrange(windows: apps, front: [], recent: [21, 10, 20], byRecency: true)
        // 21 is the most recent, so it becomes the app's row; 20 follows it.
        XCTAssertEqual(out, [E(app: 0, window: nil), E(app: 1, window: 21), E(app: 1, window: 20)])
    }

    /// The case: most apps not focused since Flick started; the other Chrome window
    /// was used a few minutes ago, so it goes above them (it had sunk past row 12).
    func testUsedSinceLaunchBeatsNotUsedSinceLaunch() {
        // Ranked rows: Chrome [405, 171], WhatsApp [94], Zed [84], YouTube tab [], Obsidian [86]
        let apps: [[UInt32]] = [[405, 171], [94], [84], [], [86]]
        let out = WindowOrder.arrange(windows: apps, front: [], recent: [88, 405, 577, 171], byRecency: true)
        XCTAssertEqual(out.prefix(2), [E(app: 0, window: 405), E(app: 0, window: 171)])
    }

    func testPredictedOrderKeepsWindowsUnderTheirApp() {
        let apps: [[UInt32]] = [[10, 11], [20]]
        let out = WindowOrder.arrange(windows: apps, front: [2], recent: [11, 20, 10], byRecency: false)
        XCTAssertEqual(out, [E(app: 0, window: 11), E(app: 0, window: 10), E(app: -1, window: 2), E(app: 1, window: nil)])
    }

    func testUnusedWindowsFollowTheirApp() {
        let out = WindowOrder.arrange(windows: [[10, 11], [20]], front: [], recent: [20], byRecency: true)
        XCTAssertEqual(out, [E(app: 0, window: 10), E(app: 0, window: 11), E(app: 1, window: nil)])
    }
}
