import Foundation

/// "This app came into focus at this time", from macOS's own usage history.
public struct FocusSpan: Equatable, Sendable {
    public let bundleID: String
    public let start: Date

    public init(bundleID: String, start: Date) {
        self.bundleID = bundleID
        self.start = start
    }
}

/// What a history source yielded, plus diagnostics that describe the data's
/// *structure* (never its content) so a parser can be fixed without reading the
/// user's raw history.
public struct SourceResult: Sendable {
    public var name: String
    public var spans: [FocusSpan] = []
    public var diagnostics: [String] = []

    public init(name: String) { self.name = name }
}

public enum HistoryImport {
    /// Focus events that aren't real destinations.
    public static let ignored: Set<String> = [
        "com.apple.loginwindow", "com.apple.ScreenSaver.Engine", "com.apple.dock",
        "com.apple.notificationcenterui", "com.apple.controlcenter", "com.apple.Spotlight",
        "com.flickformac.Flick", "com.apple.UserNotificationCenter", "com.apple.SecurityAgent",
        "com.apple.CoreServicesUIAgent",
    ]

    /// Turns focus spans into switch events: sorts, drops spans shorter than
    /// `minDwell` (pass-through apps, password-manager popups, focus-end records that
    /// sit right next to the next start), collapses repeats, keeps events before
    /// `cutoff` so imported history never overlaps the live log.
    public static func events(from spans: [FocusSpan], minDwell: TimeInterval = 1.0,
                              before cutoff: Date? = nil) -> [SwitchEvent] {
        let sorted = spans.filter { !ignored.contains($0.bundleID) }.sorted { $0.start < $1.start }
        var kept: [FocusSpan] = []
        for (i, span) in sorted.enumerated() {
            if i + 1 < sorted.count, sorted[i + 1].start.timeIntervalSince(span.start) < minDwell { continue }
            if kept.last?.bundleID == span.bundleID { continue }
            kept.append(span)
        }
        var out: [SwitchEvent] = []
        for (prev, next) in zip(kept, kept.dropFirst()) {
            if let cutoff, next.start >= cutoff { break }
            out.append(SwitchEvent(time: next.start, from: prev.bundleID, to: next.bundleID, via: .imported))
        }
        return out
    }

    public struct Preview: Sendable {
        public var sources: [SourceResult]
        public var chosen: String?
        public var events: [SwitchEvent]

        public var topPairs: [(from: String, to: String, count: Int)] {
            var counts: [String: Int] = [:]
            for e in events { counts["\(e.from ?? "")\u{1F}\(e.to)", default: 0] += 1 }
            return counts.sorted { $0.value > $1.value }.prefix(10).map {
                let parts = $0.key.split(separator: "\u{1F}", omittingEmptySubsequences: false)
                return (String(parts[0]), String(parts[1]), $0.value)
            }
        }

        public var dateRange: (Date, Date)? {
            guard let first = events.first?.time, let last = events.last?.time else { return nil }
            return (first, last)
        }

        public var shortSummary: String {
            guard let chosen, let (a, b) = dateRange else {
                return "No usable app history found. Details are in the preview file."
            }
            let f = DateFormatter()
            f.dateStyle = .medium
            let apps = Set(events.flatMap { [$0.from ?? "", $0.to] }).count
            return "\(events.count) switches between \(apps) apps, \(f.string(from: a)) to \(f.string(from: b)), from \(chosen)."
        }

        /// The preview file: aggregate counts and structure only.
        public func render() -> String {
            var lines = ["# Flick history import preview", "", shortSummary, ""]
            for s in sources {
                lines.append("## \(s.name)\(s.name == chosen ? " (chosen)" : "")")
                lines.append("focus events parsed: \(s.spans.count)")
                lines += s.diagnostics.map { "- \($0)" }
                lines.append("")
            }
            if !topPairs.isEmpty {
                lines.append("## Top transitions")
                for p in topPairs { lines.append("\(p.count)\t\(p.from) -> \(p.to)") }
            }
            return lines.joined(separator: "\n") + "\n"
        }
    }

    /// Runs every source and picks the one that yields the most switches.
    public static func preview(_ sources: [SourceResult], before cutoff: Date?) -> Preview {
        var best: (name: String, events: [SwitchEvent])?
        for s in sources {
            let ev = events(from: s.spans, before: cutoff)
            if ev.count > (best?.events.count ?? 0) { best = (s.name, ev) }
        }
        return Preview(sources: sources, chosen: best?.name, events: best?.events ?? [])
    }
}
