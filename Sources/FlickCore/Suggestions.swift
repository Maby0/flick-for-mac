import Foundation

/// Workflow suggestions ("Reply to Alex", "LinkedIn: 3 new"), shown beside the switcher.
///
/// Everything happens on the device: message text is analysed by rules into coarse signals
/// (question? request? urgency?) and a rule score decides what is worth suggesting.
public enum Suggestions {

    // MARK: On-device text signals

    public struct MessageSignals: Codable, Equatable, Sendable {
        public var isQuestion = false
        public var isRequest = false
        /// 0 none, 1 some ("today", "soon"), 2 high ("urgent", "asap").
        public var urgency = 0
        public var hasLink = false
        public var mentionsTime = false
        public init() {}
    }

    /// Rules only (portable, instant, no model). Good enough to tell "can you review this?"
    /// from "haha nice".
    public static func signals(of text: String) -> MessageSignals {
        var s = MessageSignals()
        let t = text.lowercased()
        let words = Set(t.split(whereSeparator: { !$0.isLetter && !$0.isNumber && $0 != "'" }).map(String.init))
        let starts = { (prefixes: [String]) in prefixes.contains { t.hasPrefix($0) } }
        s.isQuestion = t.contains("?") || starts(["who ", "what ", "when ", "where ", "why ", "how ", "is ", "are ",
                                                  "can ", "could ", "would ", "will ", "do ", "does ", "did ",
                                                  "have ", "has ", "should ", "shall ", "any chance", "fancy "])
        s.isRequest = ["can you", "could you", "would you", "please", "pls", "let me know", "lmk", "send me",
                       "have a look", "take a look", "review", "call me", "ring me", "get back to me", "when you get a chance"]
            .contains { t.contains($0) }
        if ["urgent", "asap", "emergency", "immediately", "right now", "important"].contains(where: { t.contains($0) }) {
            s.urgency = 2
        } else if !words.isDisjoint(with: ["today", "tonight", "soon", "now", "quick", "quickly", "deadline", "tomorrow"]) {
            s.urgency = 1
        }
        s.hasLink = t.contains("http://") || t.contains("https://") || t.contains("www.")
        s.mentionsTime = !words.isDisjoint(with: ["today", "tonight", "tomorrow", "monday", "tuesday", "wednesday",
                                                  "thursday", "friday", "saturday", "sunday", "am", "pm", "morning",
                                                  "afternoon", "evening", "o'clock", "week", "weekend"])
            || t.range(of: #"\b\d{1,2}[:.]\d{2}\b"#, options: .regularExpression) != nil
        return s
    }

    // MARK: Suggestions

    public enum Action: Codable, Equatable, Sendable {
        case openChat(app: String, name: String, phone: String?)
        case openWebApp(id: String)
    }

    public struct Candidate: Sendable, Equatable {
        public let id: String
        /// Shown on the device only (real names allowed here).
        public let title: String
        public let detail: String
        public let appID: String
        public let action: Action
        /// Rule-based 0…1.
        public let localScore: Double
        /// What makes it new: the time of the last message, the unread count. A cleared suggestion
        /// comes back when this changes (Alex writes again).
        public let version: String?

        public init(id: String, title: String, detail: String, appID: String, action: Action,
                    localScore: Double, version: String? = nil) {
            self.version = version
            self.id = id
            self.title = title
            self.detail = detail
            self.appID = appID
            self.action = action
            self.localScore = localScore
        }
    }

    /// A chat as a context source reports it. `lastIncomingText` never leaves the device.
    public struct Conversation: Sendable {
        public var name: String
        public var phone: String?
        public var appName: String
        public var appID: String
        public var lastFromMe: Bool
        public var lastIncomingText: String
        public var lastAt: Date
        public var messagesLast30Days: Int
        public var medianReplyMinutes: Double?
        /// Unread messages in the chat (from the app's own count).
        public var unread: Int
        /// A group chat. Groups are only passed in when an unread message mentions you, and
        /// then `lastIncomingText` is that message and `lastAt` its time.
        public var isGroup = false

        public init(name: String, phone: String?, appName: String, appID: String, lastFromMe: Bool,
                    lastIncomingText: String, lastAt: Date, messagesLast30Days: Int, medianReplyMinutes: Double?,
                    unread: Int = 0) {
            self.name = name
            self.phone = phone
            self.appName = appName
            self.appID = appID
            self.lastFromMe = lastFromMe
            self.lastIncomingText = lastIncomingText
            self.lastAt = lastAt
            self.messagesLast30Days = messagesLast30Days
            self.medianReplyMinutes = medianReplyMinutes
            self.unread = unread
        }
    }

    /// How far back unread chats count as "worth reading" suggestions.
    public static let unreadWindow: TimeInterval = 7 * 86400

    /// "Read Alex's message": the filler tier. Unread is unread, so no score
    /// threshold; these fill the slots the important suggestions leave (see `assemble`).
    public static func readCandidate(_ c: Conversation, now: Date) -> Candidate? {
        let age = now.timeIntervalSince(c.lastAt)
        guard c.unread > 0, age >= 0, age < unreadWindow else { return nil }
        let title = c.unread == 1 ? "Read \(c.name)'s message" : "Read \(c.unread) messages from \(c.name)"
        return Candidate(id: "read:\(c.appID):\(c.name)", title: title, detail: "unread · \(durationWords(age / 60)) ago",
                         appID: c.appID, action: .openChat(app: c.appID, name: c.name, phone: c.phone),
                         localScore: 0, version: messageVersion(c))
    }

    /// Important suggestions first (as picked), then unread chats fill the remaining slots,
    /// most recent first, never repeating a chat already suggested.
    public static func assemble(important: [(Candidate, Double)], reads: [(Candidate, Date)],
                                limit: Int = 5) -> [(Candidate, Double)] {
        var out = Array(important.prefix(limit))
        let taken = Set(out.map { chatKey($0.0.id) })
        for (read, _) in reads.sorted(by: { $0.1 > $1.1 }) where out.count < limit && !taken.contains(chatKey(read.id)) {
            out.append((read, 0))
        }
        return out
    }

    /// "reply:app:Alex" and "read:app:Alex" are the same chat.
    static func chatKey(_ id: String) -> String {
        guard let colon = id.firstIndex(of: ":") else { return id }
        return String(id[id.index(after: colon)...])
    }

    public static let replyWindow: TimeInterval = 48 * 3600

    /// "Reply to Alex" when Alex sent the last message recently.
    public static func replyCandidate(_ c: Conversation, now: Date) -> Candidate? {
        let age = now.timeIntervalSince(c.lastAt)
        guard !c.lastFromMe, age >= 0, age < replyWindow else { return nil }
        if c.isGroup { return mentionCandidate(c, age: age) }
        let sig = signals(of: c.lastIncomingText)
        // Rules: a question or request waiting on you, from someone you talk to, is worth
        // a nudge; plain messages much less so; everything fades over the day.
        var score = sig.isQuestion || sig.isRequest ? 0.65 : 0.3
        score += Double(sig.urgency) * 0.1
        if c.messagesLast30Days >= 20 { score += 0.1 }
        if let m = c.medianReplyMinutes, m < 60, age / 60 > m * 3 { score += 0.1 } // later than you usually reply
        score *= max(0.3, 1 - age / replyWindow)

        let what = sig.isQuestion ? "asked a question" : sig.isRequest ? "asked you something" : "messaged you"
        return Candidate(id: "reply:\(c.appID):\(c.name)", title: "Reply to \(c.name)",
                         detail: "\(what) · \(durationWords(age / 60)) ago", appID: c.appID,
                         action: .openChat(app: c.appID, name: c.name, phone: c.phone),
                         localScore: min(score, 1), version: messageVersion(c))
    }

    /// Someone mentioned you in a group (important tier): "Reply in Design Team" for a
    /// question or request, else "Read Design Team".
    static func mentionCandidate(_ c: Conversation, age: TimeInterval) -> Candidate {
        let sig = signals(of: c.lastIncomingText)
        let asks = sig.isQuestion || sig.isRequest
        var score = asks ? 0.75 : 0.6
        score += Double(sig.urgency) * 0.1
        score *= max(0.3, 1 - age / replyWindow)
        return Candidate(id: "reply:\(c.appID):\(c.name)", title: asks ? "Reply in \(c.name)" : "Read \(c.name)",
                         detail: "mentioned you · \(durationWords(age / 60)) ago", appID: c.appID,
                         action: .openChat(app: c.appID, name: c.name, phone: nil),
                         localScore: min(score, 1), version: messageVersion(c))
    }

    /// Whether a group message mentions you: an @-mention of one of your ids (WhatsApp stores
    /// "@" + the number in the text) or your first name as a whole word.
    public static func mentions(_ text: String, ids: [String], firstName: String?) -> Bool {
        let t = text.lowercased()
        if ids.contains(where: { !$0.isEmpty && t.contains("@" + $0.lowercased()) }) { return true }
        guard let name = firstName?.lowercased(), name.count >= 3 else { return false }
        let words = t.split(whereSeparator: { !$0.isLetter })
        return words.contains { $0 == Substring(name) }
    }

    /// "LinkedIn: 3 new" for a web app whose unread count rose since you last looked.
    public static func webAppCandidate(id: String, name: String, newCount: Int, total: Int) -> Candidate {
        Candidate(id: "web:\(id)", title: "Open \(name)", detail: "\(newCount) new · \(total) unread",
                  appID: "web:\(id)", action: .openWebApp(id: "web:\(id)"),
                  localScore: min(0.45 + 0.05 * Double(newCount), 0.7), version: String(total))
    }

    /// A chat's suggestion is new again when a later message arrives.
    static func messageVersion(_ c: Conversation) -> String {
        String(Int(c.lastAt.timeIntervalSince1970))
    }

    public static func durationWords(_ minutes: Double) -> String {
        switch minutes {
        case ..<2: return "a minute"
        case ..<60: return "\(Int(minutes)) minutes"
        case ..<120: return "an hour"
        case ..<(24 * 60): return "\(Int(minutes / 60)) hours"
        default: return "\(Int(minutes / 1440)) days"
        }
    }

    // MARK: Picking

    /// Keeps suggestions scoring at least `threshold`, best first, at most `limit`.
    public static let threshold = 0.5

    /// `sticky`: suggestions already on screen. They stay while they're still candidates
    /// (still unanswered, still recent) whatever this round's score, so the pane doesn't
    /// flicker when a score hovers around the threshold.
    public static func pick(_ items: [Candidate], threshold: Double = Suggestions.threshold,
                            limit: Int = 5, sticky: Set<String> = []) -> [(Candidate, Double)] {
        items.map { ($0, $0.localScore) }
            .filter { $0.1 >= threshold || sticky.contains($0.0.id) }
            .sorted { $0.1 > $1.1 }
            .prefix(limit).map { $0 }
    }
}
