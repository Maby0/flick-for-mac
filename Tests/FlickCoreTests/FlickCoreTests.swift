import XCTest
@testable import FlickCore

final class HabitModelTests: XCTestCase {
    func testLearnsTransitions() {
        var m = HabitModel()
        for _ in 0..<5 { m.record(from: "code", to: "chrome") }
        m.record(from: "code", to: "slack")
        let p = m.probabilities(from: "code", candidates: ["chrome", "slack", "mail"])
        XCTAssertGreaterThan(p["chrome"]!, p["slack"]!)
        XCTAssertGreaterThan(p["slack"]!, p["mail"]!)
        XCTAssertEqual(p.values.reduce(0, +), 1, accuracy: 1e-9)
    }

    func testRecentHabitsOutweighOld() {
        var m = HabitModel(decay: 0.8)
        for _ in 0..<10 { m.record(from: "code", to: "chrome") }
        for _ in 0..<10 { m.record(from: "code", to: "terminal") }
        let p = m.probabilities(from: "code", candidates: ["chrome", "terminal"])
        XCTAssertGreaterThan(p["terminal"]!, p["chrome"]!)
    }

    func testUnknownAppFallsBackToGlobalFrequency() {
        var m = HabitModel()
        for _ in 0..<5 { m.record(from: "a", to: "slack") }
        m.record(from: "a", to: "mail")
        let p = m.probabilities(from: "never-seen", candidates: ["slack", "mail"])
        XCTAssertGreaterThan(p["slack"]!, p["mail"]!)
    }
}

final class RankerTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_000_000)

    func input(current: String = "code", badges: [String: Badge] = [:]) -> RankingInput {
        RankingInput(current: current, candidates: ["mail", "slack", "chrome"],
                     mru: ["code", "chrome", "slack", "mail"], badges: badges, now: now)
    }

    func testColdStartMatchesCmdTab() {
        let i = input()
        let ranked = Ranker.order(Ranker.local(i, habits: HabitModel()), input: i).map(\.bundleID)
        XCTAssertEqual(ranked, ["chrome", "slack", "mail"])
        XCTAssertEqual(Ranker.recencyOrder(i), ["chrome", "slack", "mail"])
    }

    func testOtherWindowRowStartsLastAndRisesWithHabit() {
        // "win:code" = another window of the app you're in. Never in the MRU list, so
        // with no history it sits at the bottom…
        let i = RankingInput(current: "code", candidates: ["mail", "slack", "chrome", "win:code"],
                             mru: ["code", "chrome", "slack", "mail"], badges: [:], now: now)
        XCTAssertEqual(Ranker.order(Ranker.local(i, habits: HabitModel()), input: i).last?.bundleID, "win:code")
        // …and a habit of flipping between this app's windows lifts it to the top.
        var m = HabitModel()
        for _ in 0..<15 { m.record(from: "code", to: "win:code") }
        XCTAssertEqual(Ranker.order(Ranker.local(i, habits: m), input: i).first?.bundleID, "win:code")
    }

    func testHabitsOverrideRecencyOnceLearned() {
        var m = HabitModel()
        for _ in 0..<20 { m.record(from: "code", to: "mail") }
        let i = input()
        XCTAssertEqual(Ranker.order(Ranker.local(i, habits: m), input: i).first?.bundleID, "mail")
    }

    func testNewBadgeJumpsTheQueue() {
        let i = input(badges: ["mail": Badge(label: "1", changedAt: now.addingTimeInterval(-5))])
        XCTAssertEqual(Ranker.order(Ranker.local(i, habits: HabitModel()), input: i).first?.bundleID, "mail")
    }

    func testOldBadgeDoesNot() {
        let i = input(badges: ["mail": Badge(label: "1", changedAt: now.addingTimeInterval(-600))])
        XCTAssertEqual(Ranker.order(Ranker.local(i, habits: HabitModel()), input: i).first?.bundleID, "chrome")
    }
}

final class BadgeTrackerTests: XCTestCase {
    func testBadgesPresentAtLaunchAreNotNew() {
        var t = BadgeTracker()
        let now = Date()
        XCTAssertFalse(t.update(["settings": "1"], now: now))
        XCTAssertEqual(t.badges["settings"]?.changedAt, .distantPast)
    }

    func testAppearingAndRisingBadgesAreNew() {
        var t = BadgeTracker()
        let t0 = Date()
        t.update(["slack": "2"], now: t0)
        XCTAssertTrue(t.update(["slack": "3", "mail": "1"], now: t0 + 10))
        XCTAssertEqual(t.badges["slack"]?.changedAt, t0 + 10)
        XCTAssertEqual(t.badges["mail"]?.changedAt, t0 + 10)
    }

    func testFallingBadgeKeepsItsTime() {
        var t = BadgeTracker()
        let t0 = Date()
        t.update([:], now: t0)
        t.update(["slack": "3"], now: t0 + 1)
        XCTAssertFalse(t.update(["slack": "1"], now: t0 + 20))
        XCTAssertEqual(t.badges["slack"]?.changedAt, t0 + 1)
    }
}

final class LogAndConfigTests: XCTestCase {
    func testLogRoundTripAndStats() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("switch-\(UUID()).jsonl")
        defer { try? FileManager.default.removeItem(at: url) }
        let log = EventLog(url: url)
        log.append(SwitchEvent(time: Date(), from: "a", to: "b", via: .switcher, predictedTop: "b", recencyTop: "c", rankOfPick: 0))
        log.append(SwitchEvent(time: Date(), from: "b", to: "a", via: .other, predictedTop: "c", recencyTop: "a"))
        let events = log.readAll()
        XCTAssertEqual(events.count, 2)

        let s = Stats.compute(events)
        XCTAssertEqual(s.scored, 2)
        XCTAssertEqual(s.predictedTopHits, 1)
        XCTAssertEqual(s.recencyTopHits, 1)
        XCTAssertEqual(s.switcherPicks, 1)
        XCTAssertEqual(s.switcherTopPicks, 1)
    }

    func testPartialConfigKeepsDefaults() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("switch-\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: url) }
        try #"{"hotkeyModifier":"control","weights":{"newBadgeBoost":0.9}}"#.write(to: url, atomically: true, encoding: .utf8)
        let c = Config.load(from: url)
        XCTAssertEqual(c.hotkeyModifier, "control")
        XCTAssertEqual(c.weights.newBadgeBoost, 0.9)
        XCTAssertEqual(c.weights.habit, RankerWeights().habit)
        XCTAssertTrue(c.releaseToConfirm)
    }

    func testSaveRoundTrip() throws {
        let cfg = FileManager.default.temporaryDirectory.appendingPathComponent("switch-\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: cfg) }
        var file = Config()
        file.weights.habit = 0.4
        try file.save(to: cfg)
        XCTAssertEqual(Config.load(from: cfg).weights.habit, 0.4)
    }
}
