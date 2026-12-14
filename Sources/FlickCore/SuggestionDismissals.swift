import Foundation

/// Suggestions you cleared from the ⌘Tab pane. Hidden until there's something new: "Reply to
/// Alex" comes back when Alex writes again, "Open YouTube" when more arrives.
public final class SuggestionDismissals: @unchecked Sendable {
    public struct Entry: Codable, Equatable, Sendable {
        public var version: String?
        public var at: Date
    }

    public let url: URL
    private let lock = NSLock()
    private var entries: [String: Entry]

    public init(url: URL) {
        self.url = url
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        entries = (try? Data(contentsOf: url)).flatMap { try? decoder.decode([String: Entry].self, from: $0) } ?? [:]
    }

    /// One chat whichever way it's suggested ("Reply to Alex" / "Read Alex").
    public static func key(_ id: String) -> String {
        for (prefix, kind) in [("reply:", "chat:"), ("read:", "chat:")]
        where id.hasPrefix(prefix) {
            return kind + id.dropFirst(prefix.count)
        }
        return id
    }

    /// Whether `c` stays hidden, given cleared `entries` (a snapshot, for use off the main thread).
    public static func hides(_ c: Suggestions.Candidate, in entries: [String: Entry], now: Date) -> Bool {
        guard let e = entries[key(c.id)] else { return false }
        return e.version == c.version
    }

    public var snapshot: [String: Entry] { lock.withLock { entries } }

    public func dismiss(_ c: Suggestions.Candidate, now: Date = Date()) {
        let snapshot: [String: Entry] = lock.withLock {
            entries[Self.key(c.id)] = Entry(version: c.version, at: now)
            // A month is plenty: anything older has long been superseded.
            entries = entries.filter { now.timeIntervalSince($0.value.at) < 30 * 86400 }
            return entries
        }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? encoder.encode(snapshot).write(to: url, options: .atomic)
    }
}
