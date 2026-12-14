import XCTest
@testable import FlickCore

final class AppKeysTests: XCTestCase {
    func testNormaliseRejectsReservedAndNonLetters() {
        XCTAssertEqual(AppKeys.normalise("S"), "s")
        XCTAssertNil(AppKeys.normalise("j"))
        XCTAssertNil(AppKeys.normalise("K"))
        XCTAssertNil(AppKeys.normalise("l"), "l steps through windows")
        XCTAssertNil(AppKeys.normalise("4"))
        XCTAssertNil(AppKeys.normalise(""))
        XCTAssertNil(AppKeys.normalise("é"))
    }

    func testAssignMovesALetterBetweenApps() {
        var m = AppKeys.assign("s", to: "slack", in: [:])
        m = AppKeys.assign("s", to: "safari", in: m)
        XCTAssertEqual(m, ["safari": "s"])
        m = AppKeys.assign(nil, to: "safari", in: m)
        XCTAssertEqual(m, [:])
        XCTAssertEqual(AppKeys.assign("j", to: "x", in: ["x": "a"]), [:], "invalid letter clears")
    }

    func testSuggestUsesInitialsThenLaterLetters() {
        let apps = [("chrome", "Google Chrome"), ("chat", "ChatGPT"), ("jira", "Jira"), ("warp", "Warp"),
                    ("linkedin", "LinkedIn")]
            .map { (bundleID: $0.0, name: $0.1) }
        let m = AppKeys.suggest(for: apps, existing: ["warp": "w"])
        XCTAssertEqual(m["chrome"], "g")
        XCTAssertEqual(m["chat"], "c")
        XCTAssertEqual(m["jira"], "i", "j is reserved, so the next letter")
        XCTAssertEqual(m["warp"], "w", "existing keys are kept")
        XCTAssertEqual(m["linkedin"], "n", "l is reserved; i is taken by jira")
    }

    func testDefaultsFillInWithoutOverridingYourKeys() {
        let apps = [("chrome", "Google Chrome"), ("wa", "WhatsApp"), ("warp", "Warp"), ("cal", "Calendar"),
                    ("jira", "Jira"), ("off", "Offline")].map { (bundleID: $0.0, name: $0.1) }
        let keys = AppKeys.effective(explicit: ["chrome": "i", "off": ""], apps: apps)
        XCTAssertEqual(keys["chrome"], "i", "your key stays")
        XCTAssertEqual(keys["wa"], "w", "first letter")
        XCTAssertEqual(keys["warp"], "a", "w taken by the more-used WhatsApp → next free letter")
        XCTAssertEqual(keys["cal"], "c")
        XCTAssertEqual(keys["jira"], "r", "j reserved, i yours (Chrome) → r")
        XCTAssertNil(keys["off"], "an explicit empty key means none")
    }
}
