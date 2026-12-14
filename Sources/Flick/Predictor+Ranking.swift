import AppKit
import FlickCore

extension Predictor {
    // MARK: Ranking

    struct Row {
        let bundleID: String
        let name: String
        /// nil for web-app rows (their icon comes from WebIcon).
        let app: NSRunningApplication?
        let webApp: WebAppRule?
        let badge: String?
    }

    /// The rows the panel should show, from the ranking kept up to date by events
    /// (switches, launches/quits, badges, web tabs, settings, window counts).
    func rows() -> [Row] {
        if Date().timeIntervalSince(rankedAt) > maxRankingAge { recompute() }
        return ranking.compactMap { r in
            guard let c = lastCandidates[r.bundleID], c.app?.isTerminated != true else { return nil }
            return Row(bundleID: r.bundleID, name: c.name, app: c.app, webApp: c.webApp,
                       badge: badges[r.bundleID]?.label)
        }
    }

    var rankingSummary: String {
        config.listOrder == "predicted" ? "by habit" : "most recent first"
    }

    func recompute() {
        let cands = candidates()
        lastCandidates = cands
        rankedAt = Date()
        appKeys = computeAppKeys()
        let input = rankingInput(candidates: Array(cands.keys))
        let order = Ranker.recencyOrder(input)
        recencyTop = order.first
        if config.listOrder == "predicted" {
            ranking = Ranker.order(Ranker.local(input, habits: habits, weights: config.weights), input: input)
        } else {
            // Standard ⌘Tab order.
            ranking = order.enumerated().map { RankedApp(bundleID: $1, score: Double(order.count - $0)) }
        }
    }

    private func computeAppKeys() -> [String: String] {
        var apps: [(bundleID: String, name: String)] = []
        var seen = Set<String>()
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            guard let id = app.bundleIdentifier, id != ownBundleID, seen.insert(id).inserted else { continue }
            apps.append((id, app.localizedName ?? id))
        }
        for rule in WebAppRule.active where seen.insert(rule.virtualID).inserted {
            apps.append((rule.virtualID, rule.name))
        }
        let freq = habits.probabilities(from: nil, candidates: apps.map(\.bundleID))
        let ordered = apps.sorted { (freq[$0.bundleID] ?? 0) > (freq[$1.bundleID] ?? 0) }
        return AppKeys.effective(explicit: config.appKeys, apps: ordered)
    }

    private func rankingInput(candidates: [String]) -> RankingInput {
        RankingInput(current: mru.first, candidates: candidates.sorted(), mru: mru,
                     badges: badges, now: Date())
    }

    struct Candidate {
        let name: String
        let app: NSRunningApplication?
        let webApp: WebAppRule?
    }

    /// Everything the user can switch to right now: running apps, plus web-app tabs
    /// that have something unread or an App key. Excludes the current app/tab.
    func candidates() -> [String: Candidate] {
        var out: [String: Candidate] = [:]
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            guard let id = app.bundleIdentifier, id != ownBundleID, id != mru.first, out[id] == nil else { continue }
            out[id] = Candidate(name: app.localizedName ?? id, app: app, webApp: nil)
        }
        // Other windows (of the app you're in, too) are rows of their own, added by the
        // app delegate from its window cache (WindowOrder); the ranking stays per app.
        for (id, tab) in webTabs where id != mru.first
            && (tab.unread > (webSeen[id] ?? tab.unread) || config.appKeys[id] != nil || tab.rule.alwaysShow) {
            out[id] = Candidate(name: tab.rule.name, app: nil, webApp: tab.rule)
        }
        return out
    }

    /// You moved to another window of the app you're in: "App · other window" becomes the
    /// next ⌘Tab target (the window you just left), like the previous app normally is.
    func windowChanged(within bundleID: String) {
        let id = Self.otherWindowID(bundleID)
        mru.removeAll { $0 == id }
        mru.insert(id, at: min(1, mru.count))
        Debug.log("window change within \(bundleID): other window is next")
        recompute()
    }

    func touch(_ id: String) {
        mru.removeAll { $0 == id }
        mru.insert(id, at: 0)
        if mru.count > 200 { mru.removeLast(mru.count - 200) }
    }
}
