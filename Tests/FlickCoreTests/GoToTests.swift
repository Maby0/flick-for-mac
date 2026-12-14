import XCTest
@testable import FlickCore

final class GoToTests: XCTestCase {
    let chats = [
        GoTo.Candidate(id: "wa:Alex Smith", title: "Alex Smith", kind: "WhatsApp chat"),
        GoTo.Candidate(id: "wa:Alexa & Jo", title: "Alexa & Jo", kind: "WhatsApp chat"),
        GoTo.Candidate(id: "wa:Design Team 🎨", title: "Design Team 🎨", kind: "WhatsApp chat"),
        GoTo.Candidate(id: "app:com.apple.Pages", title: "Pages", kind: "App"),
        GoTo.Candidate(id: "wa:Zoë", title: "Zoë", kind: "WhatsApp chat"),
    ]

    func testPrefixAndWordMatchesWin() {
        let m = GoTo.rank("alex", chats)
        XCTAssertEqual(m.first?.candidate.title, "Alex Smith")
        XCTAssertEqual(m[1].candidate.title, "Alexa & Jo")
        XCTAssertTrue(GoTo.isClear(m))
        XCTAssertEqual(GoTo.rank("smith", chats).first?.candidate.title, "Alex Smith")
    }

    func testTiesGoToTheEarlierCandidateAndWholeWordsWin() {
        let two = [GoTo.Candidate(id: "recent", title: "Alex Jones", kind: "WhatsApp chat"),
                   GoTo.Candidate(id: "old", title: "Alex Smith", kind: "WhatsApp chat"),
                   GoTo.Candidate(id: "alexa", title: "Alexa", kind: "WhatsApp chat")]
        XCTAssertEqual(GoTo.rank("alex", two).map(\.candidate.id), ["recent", "old", "alexa"])
    }

    func testAccentsCaseInitialsAndTypos() {
        XCTAssertEqual(GoTo.rank("zoe", chats).first?.candidate.title, "Zoë")
        XCTAssertEqual(GoTo.rank("DT", chats).first?.candidate.title, "Design Team 🎨")
        XCTAssertEqual(GoTo.rank("alx", chats).first?.candidate.title, "Alex Smith")
    }

    func testWeakMatchIsNotClear() {
        let m = GoTo.rank("design group", chats)
        XCTAssertFalse(GoTo.isClear(m), "no text match")
        XCTAssertTrue(GoTo.rank("xyz", chats).isEmpty)
    }
}
