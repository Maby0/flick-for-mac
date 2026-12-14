import AppKit
import FlickCore

extension Predictor {
    // MARK: History

    static func replay(_ events: [SwitchEvent]) -> (HabitModel, [String]) {
        var habits = HabitModel()
        var mru: [String] = []
        for e in events {
            habits.record(from: e.from, to: e.to)
            mru.removeAll { $0 == e.to }
            mru.insert(e.to, at: 0)
        }
        return (habits, mru)
    }

    /// Replaces imported history and rebuilds the model from imported + live.
    func replaceImportedHistory(_ events: [SwitchEvent]) {
        importedLog.replaceAll(events)
        let front = mru.first
        (habits, mru) = Self.replay(events + log.readAll())
        if let front { touch(front) }
        recompute()
    }

    /// Cold-start prior from Spotlight (no permissions): apps never seen in history
    /// are ordered by when they were last used instead of alphabetically, and usage
    /// counts seed the frequency table if there is no history at all.
    func seedFromSpotlight(lastUsed: [String: Date], useCounts: [String: Double]) {
        habits.seedFrequency(useCounts)
        let known = Set(mru)
        mru += lastUsed.filter { !known.contains($0.key) }.sorted { $0.value > $1.value }.map(\.key)
        recompute()
    }
}
