import XCTest
@testable import FlickCore

final class HistoryImportTests: XCTestCase {
    let t0 = Date(timeIntervalSinceReferenceDate: 7.8e8)

    func span(_ id: String, _ offset: TimeInterval) -> FocusSpan {
        FocusSpan(bundleID: id, start: t0 + offset)
    }

    func testSpansBecomeTransitions() {
        let ev = HistoryImport.events(from: [span("b", 60), span("a", 0), span("c", 120)])
        XCTAssertEqual(ev.map { "\($0.from!)>\($0.to)" }, ["a>b", "b>c"])
        XCTAssertTrue(ev.allSatisfy { $0.via == .imported })
    }

    func testTransientAndRepeatedSpansAreDropped() {
        // a, then a 0.3 s flash of 1Password, then a again (focus-end record), then b.
        let ev = HistoryImport.events(from: [span("a", 0), span("pw", 10), span("a", 10.3), span("b", 50)])
        XCTAssertEqual(ev.map { "\($0.from!)>\($0.to)" }, ["a>b"])
    }

    func testCutoffKeepsImportBeforeLiveLog() {
        let ev = HistoryImport.events(from: [span("a", 0), span("b", 60), span("c", 120)], before: t0 + 100)
        XCTAssertEqual(ev.count, 1)
    }

    func testIgnoredSystemApps() {
        let ev = HistoryImport.events(from: [span("a", 0), span("com.apple.loginwindow", 60), span("b", 120)])
        XCTAssertEqual(ev.map { "\($0.from!)>\($0.to)" }, ["a>b"])
    }

    func testPreviewPicksRicherSourceAndSummarises() {
        var rich = SourceResult(name: "rich")
        rich.spans = [span("a", 0), span("b", 60), span("a", 120), span("b", 180)]
        var poor = SourceResult(name: "poor")
        poor.spans = [span("a", 0), span("b", 60)]
        let p = HistoryImport.preview([poor, rich], before: nil)
        XCTAssertEqual(p.chosen, "rich")
        XCTAssertEqual(p.events.count, 3)
        XCTAssertEqual(p.topPairs.first?.from, "a")
        XCTAssertEqual(p.topPairs.first?.count, 2)
        XCTAssertTrue(p.render().contains("rich (chosen)"))
    }

    func testSeedFrequencyOnlyWhenEmpty() {
        var m = HabitModel()
        m.seedFrequency(["a": 90, "b": 10])
        XCTAssertGreaterThan(m.probabilities(from: nil, candidates: ["a", "b"])["a"]!, 0.8)
        m.record(from: nil, to: "b")
        m.seedFrequency(["a": 1000])
        XCTAssertLessThan(m.global["a"]!, 20)
    }
}
