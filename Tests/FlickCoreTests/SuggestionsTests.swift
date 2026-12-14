import XCTest
@testable import FlickCore

final class SuggestionsTests: XCTestCase {
    let now = Date(timeIntervalSinceReferenceDate: 8e8)

    func testSignalsFromText() {
        let pr = Suggestions.signals(of: "Hey Sam, can you review this PR please?")
        XCTAssertTrue(pr.isQuestion)
        XCTAssertTrue(pr.isRequest)
        XCTAssertEqual(pr.urgency, 0)
        let pint = Suggestions.signals(of: "fancy a pint tonight at 7:30")
        XCTAssertTrue(pint.isQuestion, "question without a ?")
        XCTAssertEqual(pint.urgency, 1)
        XCTAssertTrue(pint.mentionsTime)
        let chat = Suggestions.signals(of: "haha nice one")
        XCTAssertFalse(chat.isQuestion || chat.isRequest)
        XCTAssertEqual(Suggestions.signals(of: "URGENT call me").urgency, 2)
        XCTAssertTrue(Suggestions.signals(of: "see https://x.com/a").hasLink)
    }

    func conversation(_ text: String, fromMe: Bool = false, hoursAgo: Double = 3, count: Int = 30) -> Suggestions.Conversation {
        Suggestions.Conversation(name: "Alex Smith", phone: "447700900000", appName: "WhatsApp",
                                 appID: "net.whatsapp.WhatsApp", lastFromMe: fromMe, lastIncomingText: text,
                                 lastAt: now.addingTimeInterval(-hoursAgo * 3600), messagesLast30Days: count,
                                 medianReplyMinutes: 20)
    }

    func testReplyCandidate() throws {
        let c = try XCTUnwrap(Suggestions.replyCandidate(conversation("can you review this PR please?"), now: now))
        XCTAssertEqual(c.title, "Reply to Alex Smith")
        XCTAssertEqual(c.detail, "asked a question · 3 hours ago")
        XCTAssertGreaterThan(c.localScore, 0.5)
    }

    func testNoReplySuggestionWhenYouSpokeLastOrItsOld() {
        XCTAssertNil(Suggestions.replyCandidate(conversation("ok?", fromMe: true), now: now))
        XCTAssertNil(Suggestions.replyCandidate(conversation("ok?", hoursAgo: 60), now: now))
    }

    func testChitChatScoresBelowThreshold() throws {
        let c = try XCTUnwrap(Suggestions.replyCandidate(conversation("haha nice one", count: 2), now: now))
        XCTAssertLessThan(c.localScore, 0.5)
    }

    func testPickRanksByLocalScore() throws {
        let a = try XCTUnwrap(Suggestions.replyCandidate(conversation("can you call me?"), now: now))
        let b = Suggestions.webAppCandidate(id: "x", name: "X", newCount: 1, total: 1)
        // The waiting question outranks one fresh notification (0.5, at threshold).
        XCTAssertEqual(Suggestions.pick([a, b]).map(\.0.id), [a.id, b.id])
    }

    func testUnreadChatsFillRemainingSlotsWithoutDuplicates() throws {
        var alex = conversation("see you later", hoursAgo: 2)
        alex.unread = 1
        var ann = conversation("can you send the file?", hoursAgo: 1)
        ann.name = "Ann"
        ann.unread = 2
        var old = conversation("hello", hoursAgo: 24 * 10)
        old.unread = 1
        XCTAssertNil(Suggestions.readCandidate(old, now: now), "older than a week")
        XCTAssertNil(Suggestions.readCandidate(conversation("hi"), now: now), "nothing unread")

        let alexRead = try XCTUnwrap(Suggestions.readCandidate(alex, now: now))
        XCTAssertEqual(alexRead.title, "Read Alex Smith's message")
        XCTAssertEqual(alexRead.detail, "unread · 2 hours ago")
        let annRead = try XCTUnwrap(Suggestions.readCandidate(ann, now: now))
        XCTAssertEqual(annRead.title, "Read 2 messages from Ann")
        let annReply = try XCTUnwrap(Suggestions.replyCandidate(ann, now: now))

        let out = Suggestions.assemble(important: [(annReply, 0.9)],
                                       reads: [(alexRead, alex.lastAt), (annRead, ann.lastAt)])
        XCTAssertEqual(out.map(\.0.title), ["Reply to Ann", "Read Alex Smith's message"],
                       "Ann appears once, as the reply; Alex's unread message fills the next slot")
    }

    func testGroupMentionsOnly() throws {
        XCTAssertTrue(Suggestions.mentions("@447700900000 can you check this?", ids: ["447700900000"], firstName: "Sam"))
        XCTAssertTrue(Suggestions.mentions("Sam, thoughts?", ids: [], firstName: "Sam"))
        XCTAssertFalse(Suggestions.mentions("samsmith said hi", ids: [], firstName: "Sam"), "whole word only")
        XCTAssertFalse(Suggestions.mentions("see you all later", ids: ["447700900000"], firstName: "Sam"))

        var group = conversation("@447700900000 can you review the deck?", hoursAgo: 2)
        group.name = "Design Team"
        group.isGroup = true
        group.unread = 18
        let c = try XCTUnwrap(Suggestions.replyCandidate(group, now: now))
        XCTAssertEqual(c.title, "Reply in Design Team")
        XCTAssertEqual(c.detail, "mentioned you · 2 hours ago")
        XCTAssertGreaterThan(c.localScore, 0.5)
    }
}

final class StickySuggestionTests: XCTestCase {
    func testShownSuggestionSurvivesAScoreDip() {
        let a = Suggestions.webAppCandidate(id: "x", name: "X", newCount: 1, total: 1)
        XCTAssertTrue(Suggestions.pick([a], threshold: 0.6).isEmpty, "below threshold, not on screen yet")
        XCTAssertEqual(Suggestions.pick([a], threshold: 0.6, sticky: [a.id]).map(\.0.id), [a.id],
                       "already on screen: stays")
        XCTAssertTrue(Suggestions.pick([], sticky: [a.id]).isEmpty, "gone once it's no longer a candidate")
    }
}

final class SuggestionDismissalTests: XCTestCase {
    func candidate(_ id: String, version: String?) -> Suggestions.Candidate {
        Suggestions.Candidate(id: id, title: "t", detail: "d", appID: "a", action: .openWebApp(id: "web:x"),
                              localScore: 0.5, version: version)
    }

    func testClearedUntilSomethingNew() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("dismiss-\(UUID().uuidString).json")
        let store = SuggestionDismissals(url: url)
        let now = Date()
        store.dismiss(candidate("reply:net.whatsapp.WhatsApp:Alex", version: "100"), now: now)
        let e = store.snapshot
        XCTAssertTrue(SuggestionDismissals.hides(candidate("reply:net.whatsapp.WhatsApp:Alex", version: "100"), in: e, now: now))
        XCTAssertTrue(SuggestionDismissals.hides(candidate("read:net.whatsapp.WhatsApp:Alex", version: "100"), in: e, now: now),
                      "the same chat as a read suggestion")
        XCTAssertFalse(SuggestionDismissals.hides(candidate("reply:net.whatsapp.WhatsApp:Alex", version: "200"), in: e, now: now),
                       "Alex wrote again")
        XCTAssertFalse(SuggestionDismissals.hides(candidate("reply:net.whatsapp.WhatsApp:Ryan", version: "100"), in: e, now: now))
        XCTAssertEqual(SuggestionDismissals(url: url).snapshot.count, 1, "kept on disk")
    }
}
