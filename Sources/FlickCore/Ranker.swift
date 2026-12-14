import Foundation

/// Tunable weights. Defaults are a starting point; the event log's stats are how
/// to tell whether a change helped.
public struct RankerWeights: Codable, Sendable {
    public var habit: Double = 0.55
    public var recency: Double = 0.35
    public var frequency: Double = 0.10
    /// Added (before normalising) to an app whose badge appeared or rose recently.
    public var newBadgeBoost: Double = 0.30
    /// Added to an app that has any badge at all.
    public var badgeBoost: Double = 0.05
    /// How long a badge change counts as "new".
    public var newBadgeWindow: TimeInterval = 90

    public init() {}

    /// Missing fields keep their defaults, so a config can override one weight.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        habit = try c.decodeIfPresent(Double.self, forKey: .habit) ?? habit
        recency = try c.decodeIfPresent(Double.self, forKey: .recency) ?? recency
        frequency = try c.decodeIfPresent(Double.self, forKey: .frequency) ?? frequency
        newBadgeBoost = try c.decodeIfPresent(Double.self, forKey: .newBadgeBoost) ?? newBadgeBoost
        badgeBoost = try c.decodeIfPresent(Double.self, forKey: .badgeBoost) ?? badgeBoost
        newBadgeWindow = try c.decodeIfPresent(TimeInterval.self, forKey: .newBadgeWindow) ?? newBadgeWindow
    }
}

public struct RankedApp: Equatable, Sendable {
    public let bundleID: String
    public let score: Double

    public init(bundleID: String, score: Double) {
        self.bundleID = bundleID
        self.score = score
    }
}

/// Everything the ranker needs, captured at one moment.
public struct RankingInput: Sendable {
    public var current: String?
    /// Switchable apps, excluding the current one.
    public var candidates: [String]
    /// Most-recently-used order, most recent first (may include apps not running).
    public var mru: [String]
    public var badges: [String: Badge]
    public var now: Date

    public init(current: String?, candidates: [String], mru: [String],
                badges: [String: Badge], now: Date) {
        self.current = current
        self.candidates = candidates
        self.mru = mru
        self.badges = badges
        self.now = now
    }
}

public enum Ranker {
    /// The ordering Cmd-Tab would give: MRU, then anything never used, by name order
    /// of the candidate list. This is the baseline to beat.
    public static func recencyOrder(_ input: RankingInput) -> [String] {
        let position = Dictionary(input.mru.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        return input.candidates.enumerated().sorted { a, b in
            let pa = position[a.element] ?? Int.max
            let pb = position[b.element] ?? Int.max
            return pa != pb ? pa < pb : a.offset < b.offset
        }.map(\.element)
    }

    /// Local-only distribution: habits + recency + frequency + badges. Instant, and
    /// with no history it reduces to recency order, i.e. Cmd-Tab behaviour.
    public static func local(_ input: RankingInput, habits: HabitModel,
                             weights: RankerWeights = RankerWeights()) -> [String: Double] {
        let cands = input.candidates
        guard !cands.isEmpty else { return [:] }

        let habit = habits.probabilities(from: input.current, candidates: cands)
        let freq = habits.probabilities(from: nil, candidates: cands)

        let order = recencyOrder(input)
        var recency: [String: Double] = [:]
        for (i, id) in order.enumerated() { recency[id] = 1.0 / Double(i + 1) }
        recency = normalised(recency)

        // With little evidence out of the current app, lean on recency instead.
        let confidence = min(habits.evidence(from: input.current) / 10.0, 1.0)
        let wHabit = weights.habit * confidence
        let wRecency = weights.recency + weights.habit * (1 - confidence)

        var scores: [String: Double] = [:]
        for id in cands {
            var s = wHabit * (habit[id] ?? 0)
                + wRecency * (recency[id] ?? 0)
                + weights.frequency * (freq[id] ?? 0)
            if let badge = input.badges[id] {
                s += weights.badgeBoost
                if input.now.timeIntervalSince(badge.changedAt) <= weights.newBadgeWindow {
                    s += weights.newBadgeBoost
                }
            }
            scores[id] = s
        }
        return normalised(scores)
    }

    public static func hasFreshNotification(_ input: RankingInput, weights: RankerWeights = RankerWeights()) -> Bool {
        input.candidates.contains { id in
            guard let b = input.badges[id] else { return false }
            return input.now.timeIntervalSince(b.changedAt) <= weights.newBadgeWindow
        }
    }

    /// Sort a distribution, breaking ties by recency so the order is stable.
    public static func order(_ scores: [String: Double], input: RankingInput) -> [RankedApp] {
        let tiebreak = Dictionary(recencyOrder(input).enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        return scores.map { RankedApp(bundleID: $0.key, score: $0.value) }.sorted { a, b in
            if abs(a.score - b.score) > 1e-9 { return a.score > b.score }
            return (tiebreak[a.bundleID] ?? .max) < (tiebreak[b.bundleID] ?? .max)
        }
    }
}
