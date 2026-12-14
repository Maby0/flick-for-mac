import AppKit
import FlickCore
import FlickMac

/// Watches Chrome for tabs of known web apps (LinkedIn, Gmail, …) and brings one
/// forward on demand, via AppleScript. The list script filters by URL inside Chrome,
/// so only matching tabs' titles ever reach Flick. Needs the one-time Automation
/// permission ("Flick wants to control Google Chrome").
final class ChromeTabWatcher {
    static let chromeID = "com.google.Chrome"

    enum Automation: Equatable { case allowed, denied, notAsked, chromeNotRunning }

    /// Called on the main thread when the matched tabs change.
    var onUpdate: (([WebAppTab]) -> Void)?

    private let queue = DispatchQueue(label: "flick.tabs", qos: .utility)
    private var timer: DispatchSourceTimer?
    private var last: [WebAppTab]?
    private let scriptURL: URL
    private var lastError: String?
    /// Only touched on `queue`.
    private var rules: [WebAppRule] = []
    /// Per site, the tab last seen showing in Chrome's front window (queue only).
    private var recent: [String: BrowserTab] = [:]
    /// Chrome window id → profile folder, learned from each window's avatar once it's on
    /// the current Space; a window's profile never changes (queue only).
    private var windowProfiles: [Int: String] = [:]

    private let recentURL: URL

    init(rules: [WebAppRule], supportDir: URL) {
        scriptURL = supportDir.appendingPathComponent("chrome-tabs.applescript")
        // Which tab of each site you looked at last survives restarts (otherwise the
        // fallback can pick a tab you haven't seen in ages).
        recentURL = supportDir.appendingPathComponent("web-recent.json")
        if let data = try? Data(contentsOf: recentURL),
           let saved = try? JSONDecoder().decode([String: BrowserTab].self, from: data) {
            recent = saved
        }
        setRules(rules)
    }

    /// Sites changed in Settings: rewrite the (URL-filtering) script and re-match.
    func setRules(_ newRules: [WebAppRule]) {
        queue.async { [self] in
            rules = newRules
            last = nil
            try? ChromeScripts.list(hosts: newRules.flatMap(\.hosts))
                .write(to: scriptURL, atomically: true, encoding: .utf8)
        }
    }

    func start(interval: TimeInterval = 3) {
        guard timer == nil else { return }
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now() + 1, repeating: interval, leeway: .milliseconds(500))
        t.setEventHandler { [weak self] in self?.poll() }
        t.resume()
        timer = t
    }

    /// Polls now rather than at the next tick (leaving Chrome: which tab you left on).
    func pollNow() {
        guard timer != nil else { return }
        queue.async { [weak self] in self?.poll() }
    }

    func stop() {
        timer?.cancel()
        timer = nil
        queue.async { [weak self] in
            self?.last = nil
            DispatchQueue.main.async { self?.onUpdate?([]) }
        }
    }

    private func poll() {
        guard !rules.isEmpty,
              !NSRunningApplication.runningApplications(withBundleIdentifier: Self.chromeID).isEmpty else {
            return deliver([])
        }
        guard let output = runOSAScript() else { return }
        var tabs = WebApps.parse(output)
        if rules.contains(where: { $0.profile != nil }) {
            learnWindowProfiles(WebApps.parseWindows(output))
            tabs = tabs.map { var t = $0; t.windowProfile = windowProfiles[t.windowID]; return t }
        }
        let updated = WebApps.updateRecent(recent, tabs: tabs, rules: rules)
        if updated != recent {
            recent = updated
            try? JSONEncoder().encode(updated).write(to: recentURL, options: .atomic)
        }
        deliver(WebApps.match(tabs, rules: rules, recent: recent))
    }

    /// Pairs Chrome's windows (id, bounds, front-to-back) with the on-screen windows (frame,
    /// front-to-back) and reads each new window's profile from its avatar. Only runs for
    /// windows not seen before.
    private func learnWindowProfiles(_ windows: [WebApps.ChromeWindow]) {
        if windows.isEmpty { return Debug.log("chrome window profiles: no window records in the list output") }
        let live = Set(windows.map(\.id))
        windowProfiles = windowProfiles.filter { live.contains($0.key) }
        let unknown = windows.filter { $0.visible && windowProfiles[$0.id] == nil && $0.bounds.count == 4 }
        guard !unknown.isEmpty,
              let chrome = NSRunningApplication.runningApplications(withBundleIdentifier: Self.chromeID).first
        else { return }
        let profiles = ChromeProfiles.profiles()
        guard profiles.count > 1 else { return }
        var ax = ChromeProfiles.axWindows(pid: chrome.processIdentifier)
        for w in windows.sorted(by: { $0.order < $1.order }) where w.visible && w.bounds.count == 4 {
            let frame = CGRect(x: w.bounds[0], y: w.bounds[1], width: w.bounds[2] - w.bounds[0], height: w.bounds[3] - w.bounds[1])
            guard let i = ax.firstIndex(where: { abs($0.frame.minX - frame.minX) <= 2 && abs($0.frame.minY - frame.minY) <= 2
                && abs($0.frame.width - frame.width) <= 2 && abs($0.frame.height - frame.height) <= 2 }) else { continue }
            let match = ax.remove(at: i) // same bounds: the next window front-to-back takes the next match
            if windowProfiles[w.id] == nil, let dir = ChromeProfiles.profileDir(of: match.element, profiles: profiles) {
                windowProfiles[w.id] = dir
            }
        }
        let byOrder = windows.sorted { $0.order < $1.order }.filter(\.visible)
            .map { "w\($0.order)=\(windowProfiles[$0.id] ?? "?")" }.joined(separator: " ")
        Debug.log("chrome window profiles known: \(windowProfiles.count) of \(windows.filter(\.visible).count) visible (\(byOrder))")
    }

    private func deliver(_ tabs: [WebAppTab]) {
        guard tabs != last else { return }
        last = tabs
        Debug.log("web tabs: " + (tabs.isEmpty ? "none" : tabs.map {
            "\($0.rule.id)=\($0.unread)@w\($0.tab.windowOrder)t\($0.tab.tabIndex)\($0.onPath ? "" : "(not on its page)")"
        }.joined(separator: " ")))
        DispatchQueue.main.async { [weak self] in self?.onUpdate?(tabs) }
    }

    /// osascript in a child process: keeps AppleScript off Flick's threads, and a
    /// hung Chrome can only stall this poll (killed after 3 s), never the switcher.
    private func runOSAScript() -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        p.arguments = [scriptURL.path]
        let out = Pipe(), err = Pipe()
        p.standardOutput = out
        p.standardError = err
        let done = DispatchSemaphore(value: 0)
        p.terminationHandler = { _ in done.signal() }
        // Until Automation is allowed, the first run shows the consent prompt and blocks
        // on it; killing it early dismisses the prompt and re-asks every poll.
        let limit: TimeInterval = Self.automationStatus() == .allowed ? 3 : 120
        do { try p.run() } catch { return nil }
        if done.wait(timeout: .now() + limit) == .timedOut {
            p.terminate()
            Debug.log("web tabs: Chrome didn't answer within \(Int(limit)) s")
            return nil
        }
        let text = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        guard p.terminationStatus == 0 else {
            let message = String(decoding: err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if message != lastError {
                lastError = message
                Debug.log("web tabs: osascript failed: \(message.suffix(120))")
            }
            return nil
        }
        lastError = nil
        return text.trimmingCharacters(in: .newlines)
    }

    /// Brings the tab's window forward on that tab and activates Chrome. Runs
    /// in-process (a precompiled-per-call NSAppleScript) because it's on the switch
    /// path, where spawning osascript would add ~50 ms.
    @MainActor
    func activate(_ tab: WebAppTab) -> Bool {
        var error: NSDictionary?
        let started = Date()
        let result = NSAppleScript(source: ChromeScripts.activate(tab))?.executeAndReturnError(&error)
        Debug.log(String(format: "web tab \(tab.rule.id): %@ in %.0f ms",
                         result?.stringValue ?? "error \(error?[NSAppleScript.errorNumber] ?? "?")",
                         Date().timeIntervalSince(started) * 1000))
        return result?.stringValue == "exact" || result?.stringValue == "host"
    }

    /// Whether Flick may send Apple Events to Chrome, without prompting.
    static func automationStatus() -> Automation {
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: chromeID).isEmpty else {
            return .chromeNotRunning
        }
        var target = AEAddressDesc()
        let id = Array(chromeID.utf8)
        AECreateDesc(DescType(typeApplicationBundleID), id, id.count, &target)
        defer { AEDisposeDesc(&target) }
        switch AEDeterminePermissionToAutomateTarget(&target, AEEventClass(typeWildCard), AEEventID(typeWildCard), false) {
        case noErr: return .allowed
        case OSStatus(errAEEventNotPermitted): return .denied
        default: return .notAsked
        }
    }
}

/// Row icon for a web app: its glyph on a rounded tile in the brand colour.
enum WebIcon {
    private static var cache: [String: NSImage] = [:]

    static func image(_ rule: WebAppRule) -> NSImage {
        let key = "\(rule.id)|\(rule.glyph)|\(rule.rgb.0),\(rule.rgb.1),\(rule.rgb.2)"
        if let cached = cache[key] { return cached }
        let size = NSSize(width: 64, height: 64)
        let image = NSImage(size: size, flipped: false) { rect in
            let color = NSColor(red: rule.rgb.0, green: rule.rgb.1, blue: rule.rgb.2, alpha: 1)
            color.setFill()
            NSBezierPath(roundedRect: rect.insetBy(dx: 4, dy: 4), xRadius: 14, yRadius: 14).fill()
            let font = NSFont.systemFont(ofSize: rule.glyph.count > 1 ? 30 : 34, weight: .bold)
            let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.white]
            let text = NSAttributedString(string: rule.glyph, attributes: attrs)
            let t = text.size()
            text.draw(at: NSPoint(x: rect.midX - t.width / 2, y: rect.midY - t.height / 2))
            return true
        }
        cache[key] = image
        return image
    }
}
