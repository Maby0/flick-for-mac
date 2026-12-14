import Foundation

/// A running application, identified by bundle ID.
public struct AppRef: Hashable, Codable, Sendable {
    public let bundleID: String
    public let name: String

    public init(bundleID: String, name: String) {
        self.bundleID = bundleID
        self.name = name
    }
}

/// How a switch happened. Only `.switcher` switches were made through our panel;
/// everything else (Cmd-Tab, Dock clicks, links opening apps) is still logged,
/// because it is still a navigation habit and still a prediction we can score.
/// `.imported` switches come from macOS usage history, not from watching live.
public enum SwitchVia: String, Codable, Sendable {
    case switcher
    case other
    case imported
}

/// One line of the event log. The log is the source of truth: the habit model is
/// rebuilt by replaying it at launch.
public struct SwitchEvent: Codable, Sendable, Equatable {
    public let time: Date
    public let from: String?
    public let to: String
    public let via: SwitchVia
    /// Top of the ranking at the moment of the switch.
    public let predictedTop: String?
    /// What plain most-recently-used order (Cmd-Tab) would have put first.
    public let recencyTop: String?
    /// Position of `to` in the ranking shown, when via == .switcher.
    public let rankOfPick: Int?

    public init(time: Date, from: String?, to: String, via: SwitchVia,
                predictedTop: String? = nil, recencyTop: String? = nil,
                rankOfPick: Int? = nil) {
        self.time = time
        self.from = from
        self.to = to
        self.via = via
        self.predictedTop = predictedTop
        self.recencyTop = recencyTop
        self.rankOfPick = rankOfPick
    }
}

/// Dock badge state for one app.
public struct Badge: Equatable, Sendable {
    public let label: String
    /// When the badge last appeared or its count went up.
    public let changedAt: Date

    public init(label: String, changedAt: Date) {
        self.label = label
        self.changedAt = changedAt
    }
}

/// Turns successive Dock badge snapshots into badges with "when did this last
/// change" times. The first snapshot is the state at launch: those badges are old
/// news (a standing "1" on System Settings), so they are dated `.distantPast`
/// rather than treated as just-arrived notifications.
public struct BadgeTracker: Sendable {
    public private(set) var badges: [String: Badge] = [:]
    private var primed = false

    public init() {}

    /// Returns true if any badge appeared or went up.
    @discardableResult
    public mutating func update(_ labels: [String: String], now: Date) -> Bool {
        var next: [String: Badge] = [:]
        var sawNew = false
        for (id, label) in labels {
            if !primed {
                next[id] = Badge(label: label, changedAt: .distantPast)
            } else if let old = badges[id], !Self.increased(from: old.label, to: label) {
                next[id] = Badge(label: label, changedAt: old.changedAt)
            } else {
                next[id] = Badge(label: label, changedAt: now)
                sawNew = true
            }
        }
        badges = next
        primed = true
        return sawNew
    }

    static func increased(from old: String, to new: String) -> Bool {
        if let a = Int(old), let b = Int(new) { return b > a }
        return old != new
    }
}
