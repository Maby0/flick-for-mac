import Foundation

/// Learns "after app A, the user goes to app B" from the switch history.
///
/// First-order transition counts with per-row exponential decay: each time the user
/// leaves A, A's row is multiplied by `decay` before the new transition is added, so
/// recent habits outweigh old ones without any wall-clock arithmetic. A global
/// frequency table is the backoff for apps never seen after A.
public struct HabitModel: Sendable {
    public let decay: Double
    /// Pseudo-count mass given to the global backoff.
    public let smoothing: Double

    private(set) var transitions: [String: [String: Double]] = [:]
    private(set) var global: [String: Double] = [:]
    private let globalDecay = 0.999

    public init(decay: Double = 0.97, smoothing: Double = 1.0) {
        self.decay = decay
        self.smoothing = smoothing
    }

    public mutating func record(from: String?, to: String) {
        for key in global.keys { global[key]! *= globalDecay }
        global[to, default: 0] += 1

        guard let from, from != to else { return }
        var row = transitions[from] ?? [:]
        for key in row.keys { row[key]! *= decay }
        row[to, default: 0] += 1
        transitions[from] = row
    }

    /// Seeds the global frequency table from usage counts (e.g. Spotlight's
    /// kMDItemUseCount) when there is no history yet, scaled to `mass` pseudo-switches
    /// so real switches quickly outweigh it. No-op once anything has been recorded.
    public mutating func seedFrequency(_ counts: [String: Double], mass: Double = 20) {
        guard global.isEmpty else { return }
        let total = counts.values.reduce(0, +)
        guard total > 0 else { return }
        global = counts.mapValues { $0 / total * mass }
    }

    /// P(next = c | current = from) over `candidates`, normalised to sum to 1.
    public func probabilities(from: String?, candidates: [String]) -> [String: Double] {
        guard !candidates.isEmpty else { return [:] }
        let row = from.flatMap { transitions[$0] } ?? [:]
        let globalTotal = candidates.reduce(0) { $0 + (global[$1] ?? 0) }

        var scores: [String: Double] = [:]
        for c in candidates {
            let backoff = globalTotal > 0 ? (global[c] ?? 0) / globalTotal : 1.0 / Double(candidates.count)
            scores[c] = (row[c] ?? 0) + smoothing * backoff
        }
        return normalised(scores)
    }

    /// How much evidence exists for transitions out of `from`, in decayed switches.
    public func evidence(from: String?) -> Double {
        guard let from, let row = transitions[from] else { return 0 }
        return row.values.reduce(0, +)
    }
}

func normalised(_ scores: [String: Double]) -> [String: Double] {
    let total = scores.values.reduce(0, +)
    guard total > 0 else {
        let even = 1.0 / Double(max(scores.count, 1))
        return scores.mapValues { _ in even }
    }
    return scores.mapValues { $0 / total }
}
