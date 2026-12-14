import AppKit
import FlickCore

/// Owns the live ranking state. The ranking is computed locally in microseconds;
/// nothing here touches the network.
@MainActor
final class Predictor {
    var config: Config
    let log: EventLog
    /// History imported from macOS usage data; replayed before the live log.
    let importedLog: EventLog
    var habits: HabitModel
    /// Bundle IDs, most recent first. mru[0] is the frontmost app.
    var mru: [String] = []
    var badgeTracker = BadgeTracker()
    /// Unread counts of web-app tabs (LinkedIn, Gmail…), tracked like Dock badges.
    var webBadgeTracker = BadgeTracker()
    var badges: [String: Badge] {
        badgeTracker.badges.merging(webBadgeTracker.badges) { a, _ in a }
    }
    /// Matched Chrome tabs by virtual ID (`web:linkedin`).
    var webTabs: [String: WebAppTab] = [:]
    /// Unread count when the user last looked at each web app. A tab gets a row only
    /// when its count rises above this, so a standing "Inbox (144)" isn't a row forever.
    var webSeen: [String: Int] = [:]
    /// Web apps you went to that Chrome has since been seen showing (see WebTabLeave).
    var webShown: Set<String> = []
    /// Brings a web-app tab forward (set by the app delegate to the Chrome watcher).
    var activateWebTab: ((WebAppTab) -> Bool)?
    /// Opens a web app's page in a new tab (when no tab is on its page).
    var openWebPage: ((WebAppRule) -> Void)?
    /// The window you were in when you last left each app. Used to go back to *that*
    /// window when it's on another Space (full screen), which plain activation doesn't.
    var lastWindow: [String: CGWindowID] = [:]

    /// Called when an app loses the front: remember its focused window (AX, off-main).
    func appDeactivated(_ app: NSRunningApplication) {
        guard let id = app.bundleIdentifier, id != ownBundleID else { return }
        axQueue.async { [weak self] in
            guard let wid = WindowList.focusedWindowID(of: app) else { return }
            DispatchQueue.main.async { self?.lastWindow[id] = wid }
        }
    }

    /// On-screen window counts by bundle ID, kept fresh by the app delegate. The app
    /// you're in gets an "other window" row when it has two or more. Re-ranks only when
    /// they actually change (they're re-read every few seconds).
    var windowCounts: [String: Int] = [:] {
        didSet { if windowCounts != oldValue { recompute() } }
    }

    /// Your App keys plus first-letter defaults for every running app and web app (most
    /// used first wins a shared letter). Defaults are computed, never saved to config.
    var appKeys: [String: String] = [:]

    /// Candidates from the last recompute: the ⌘Tab path reads these instead of asking
    /// macOS for running apps again (~12 ms → well under 1 ms).
    var lastCandidates: [String: Candidate] = [:]
    var rankedAt = Date.distantPast
    /// Rankings older than this are redone at ⌘Tab: the fresh-badge boost expires by time.
    let maxRankingAge: TimeInterval = 10

    /// `win:<bundleID>`: "another window of this app", a destination of its own so the
    /// habit model can learn window-to-window switches within one app.
    nonisolated static func otherWindowID(_ bundleID: String) -> String { "win:\(bundleID)" }
    nonisolated static func isOtherWindow(_ id: String) -> Bool { id.hasPrefix("win:") }
    /// The real app behind an id (strips `win:`).
    nonisolated static func realApp(_ id: String) -> String { isOtherWindow(id) ? String(id.dropFirst(4)) : id }
    var windowTitle: String?

    /// Last computed ranking, logged with the next switch so predictions can be scored.
    var ranking: [RankedApp] = []
    var recencyTop: String?

    /// Set just before we activate an app from the panel, so the resulting activation
    /// is logged as a switcher pick with its rank.
    var pendingPick: (bundleID: String, rank: Int)?

    let ownBundleID = Bundle.main.bundleIdentifier ?? "com.flickformac.Flick"
    let axQueue = DispatchQueue(label: "flick.ax", qos: .userInitiated)

    init(config: Config, log: EventLog, importedLog: EventLog) {
        self.config = config
        self.log = log
        self.importedLog = importedLog
        (habits, mru) = Self.replay(importedLog.readAll() + log.readAll())

        if let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier, front != ownBundleID {
            touch(front)
        }
        recompute()
    }

    /// Applies an edited config live: weights take effect on the next recompute.
    func apply(_ new: Config) {
        config = new
        recompute()
    }

    var firstLiveEventTime: Date? { log.readAll().first?.time }
}
