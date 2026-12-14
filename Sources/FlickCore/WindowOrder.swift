import Foundation

/// Where each window of a multi-window app goes in the ⌘Tab list. Every window is its own
/// row (no more → to open an app's windows). The app rows keep their
/// ranked order; an app with several windows shows its most recent window in its place,
/// and its other windows slot in among the other rows by when you last used them, so a
/// WhatsApp call and its chat window interleave with the apps you move between.
public enum WindowOrder {
    public struct Entry: Equatable, Sendable {
        /// Index into the app rows, or -1 for the app you're in (not in the ranked rows).
        public let app: Int
        /// The window, or nil for a plain app row (one window, or none known).
        public let window: UInt32?

        public init(app: Int, window: UInt32?) {
            self.app = app
            self.window = window
        }
    }

    /// - windows: each ranked app row's windows (front to back); 2 or more get a row each.
    /// - front: windows of the app you're in, other than the one you're in.
    /// - recent: window ids by last use, most recent first (what Flick has seen).
    /// - byRecency: interleave by use (the standard ⌘Tab order); otherwise an app's
    ///   windows stay together under it (predicted order).
    public static func arrange(windows: [[UInt32]], front: [UInt32], recent: [UInt32], byRecency: Bool) -> [Entry] {
        var rank: [UInt32: Int] = [:]
        for (i, w) in recent.enumerated() where rank[w] == nil { rank[w] = i }
        func byUse(_ ws: [UInt32]) -> [UInt32] {
            ws.enumerated().sorted { a, b in
                switch (rank[a.element], rank[b.element]) {
                case let (x?, y?): return x < y
                case (_?, nil): return true
                case (nil, _?): return false
                default: return a.offset < b.offset
                }
            }.map(\.element)
        }

        var out: [Entry] = []
        var key: [Int?] = [] // parallel to out: recency rank of the row's window
        var noData = Set<Int>() // rows with no windows at all (web-app tabs): no opinion
        var extras: [Entry] = []
        for (i, ws) in windows.enumerated() {
            let ordered = byUse(ws)
            if ordered.count >= 2 {
                out.append(Entry(app: i, window: ordered[0]))
                extras += ordered.dropFirst().map { Entry(app: i, window: $0) }
            } else {
                out.append(Entry(app: i, window: nil))
            }
            key.append(ordered.first.flatMap { rank[$0] })
            if ws.isEmpty { noData.insert(out.count - 1) }
        }
        extras += byUse(front).map { Entry(app: -1, window: $0) }

        // Known ones first, most recent first, so each lands among rows already placed.
        let known = extras.filter { rank[$0.window!] != nil }.sorted { rank[$0.window!]! < rank[$1.window!]! }
        let unknown = extras.filter { rank[$0.window!] == nil }
        for e in known + unknown {
            let k = rank[e.window!]
            let ownLast = out.lastIndex { $0.app == e.app && e.app >= 0 }
            var at: Int
            if byRecency, let k {
                // Before the first row used less recently. Rows not used since Flick started
                // count as older than anything that was (2026-09-28: a window used minutes
                // ago sank below every app, past the panel's last row). Rows that can't have
                // window data (web-app tabs) are skipped over.
                at = out.indices.first { i in
                    if let rk = key[i] { return rk > k }
                    return !noData.contains(i)
                } ?? out.count
                if let ownLast, e.app >= 0, at <= out.firstIndex(where: { $0.app == e.app })! { at = ownLast + 1 }
            } else if let ownLast {
                at = ownLast + 1
            } else if let first = out.first {
                // The app you're in, never used since Flick started: near the top, after the
                // first app's rows (never splitting an app's windows).
                at = (out.lastIndex { $0.app == first.app } ?? 0) + 1
            } else {
                at = 0
            }
            out.insert(e, at: at)
            key.insert(k, at: at)
            noData = Set(noData.map { $0 >= at ? $0 + 1 : $0 })
        }
        return out
    }
}
