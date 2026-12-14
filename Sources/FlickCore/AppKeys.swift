import Foundation

/// Per-app letters for the switcher panel: press the letter while the panel is open to
/// jump to that app. j and k move up and down; l steps through the highlighted app's
/// windows, so those three can't be app keys.
public enum AppKeys {
    public static let reserved: Set<Character> = ["j", "k", "l"]

    /// A single a–z letter that isn't reserved, lowercased; nil otherwise.
    public static func normalise(_ input: String) -> String? {
        guard let c = input.lowercased().first, c.isASCII, c.isLetter, !reserved.contains(c) else { return nil }
        return String(c)
    }

    /// Assigns `key` to `bundleID` (or clears it when nil). A letter belongs to one app,
    /// so it is taken away from whichever app had it.
    public static func assign(_ key: String?, to bundleID: String, in map: [String: String]) -> [String: String] {
        var out = map
        guard let key = key.flatMap(normalise) else {
            out[bundleID] = nil
            return out
        }
        for (id, k) in out where k == key { out[id] = nil }
        out[bundleID] = key
        return out
    }

    /// Letters for apps that don't have one yet, most-used first: the first free letter
    /// of the app's name, else any later letter in it. Apps with no free letter are skipped.
    public static func suggest(for apps: [(bundleID: String, name: String)], existing: [String: String],
                               limit: Int = 12) -> [String: String] {
        var map = existing
        var used = Set(existing.values)
        var added = 0
        for app in apps where map[app.bundleID] == nil {
            guard added < limit else { break }
            let letters = app.name.lowercased().compactMap { normalise(String($0)) }
            guard let pick = letters.first(where: { !used.contains($0) }) else { continue }
            map[app.bundleID] = pick
            used.insert(pick)
            added += 1
        }
        return map
    }

    /// Your keys plus a default for every other app: the first free letter of its name
    /// (first letter unless taken), in `apps` order, so pass the most-used first. An
    /// explicit "" means "no key" and blocks the default. Defaults are never written to
    /// config, so your own choices are never overwritten.
    public static func effective(explicit: [String: String], apps: [(bundleID: String, name: String)]) -> [String: String] {
        let auto = suggest(for: apps, existing: explicit, limit: .max)
        return auto.filter { !$0.value.isEmpty }
    }
}
