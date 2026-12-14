import Foundation

/// "Go to…": type a few letters ("alex") and jump to a destination inside an app
/// (a WhatsApp chat), an app, or a web app.
/// Matching is local and instant.
public enum GoTo {
    public struct Candidate: Sendable, Equatable {
        public let id: String
        /// What the user would call it: a chat name, an app name.
        public let title: String
        /// Where it lives, for display ("WhatsApp chat", "App", "Web app").
        public let kind: String

        public init(id: String, title: String, kind: String) {
            self.id = id
            self.title = title
            self.kind = kind
        }
    }

    public struct Match: Sendable, Equatable {
        public let candidate: Candidate
        public let score: Double

        public init(candidate: Candidate, score: Double) {
            self.candidate = candidate
            self.score = score
        }
    }

    /// 0…1. Whole title or a word starting with the query scores highest, then a substring,
    /// then letters in order (typos aside, "alx" still finds "Alex"). Case and accents ignored.
    public static func score(_ query: String, _ title: String) -> Double {
        let q = normalise(query), t = normalise(title)
        guard !q.isEmpty, !t.isEmpty else { return 0 }
        if t == q { return 1 }
        let words = t.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        if words.first == q { return 0.97 }             // "alex" → "Alex Smith"
        if t.hasPrefix(q) { return 0.95 }               // "alex" → "Alexa & Jo"
        if words.contains(q) { return 0.93 }            // "smith" → "Alex Smith"
        if words.contains(where: { $0.hasPrefix(q) }) { return 0.9 }
        let initials = String(words.compactMap(\.first))
        if q.count >= 2, initials.hasPrefix(q) { return 0.8 }
        if t.contains(q) { return 0.7 }
        // Letters in order, penalised by how spread out they are.
        var ti = t.startIndex, first: String.Index?, last = t.startIndex
        for c in q {
            guard let found = t[ti...].firstIndex(of: c) else { return 0 }
            if first == nil { first = found }
            last = found
            ti = t.index(after: found)
        }
        let span = Double(t.distance(from: first!, to: last) + 1)
        return 0.5 * Double(q.count) / span
    }

    /// Ties keep the candidates' order, so pass them most relevant first (e.g. chats
    /// newest first): of two "Alex"s, the one you talked to last wins.
    public static func rank(_ query: String, _ candidates: [Candidate], limit: Int = 8) -> [Match] {
        let scored = candidates.enumerated().map { ($0.offset, Match(candidate: $0.element, score: score(query, $0.element.title))) }
        let kept = scored.filter { $0.1.score > 0.2 }
        let sorted = kept.sorted { a, b in a.1.score != b.1.score ? a.1.score > b.1.score : a.0 < b.0 }
        return sorted.prefix(limit).map(\.1)
    }

    /// A clear match: a whole-word or prefix match.
    public static func isClear(_ matches: [Match]) -> Bool {
        guard let top = matches.first else { return false }
        return top.score >= 0.9
    }

    static func normalise(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
