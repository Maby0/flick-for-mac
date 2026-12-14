import AppKit
import FlickCore

/// Keeps up to three workflow suggestions ready for the switcher's right-hand pane.
/// Refreshes in the background (every minute, and after switches, throttled); re-reads
/// WhatsApp only when its database changed. Message text is analysed on this Mac by rules
/// and never leaves it (see Suggestions in FlickCore).
@MainActor
final class SuggestionEngine {
    struct Shown {
        let candidate: Suggestions.Candidate
        let score: Double
    }

    private(set) var current: [Shown] = []
    /// Suggestions you cleared (⌥1–5 or ⌫ in the pane), hidden until something new.
    let dismissals = SuggestionDismissals(url: AppDelegate.supportDir.appendingPathComponent("dismissed-suggestions.json"))
    private var config: Config
    private let predictor: Predictor
    private var timer: Timer?
    private var lastRun = Date.distantPast
    private var lastDBChange: Date?
    private var conversations: [Suggestions.Conversation] = []
    private var running = false

    init(config: Config, predictor: Predictor) {
        self.config = config
        self.predictor = predictor
        apply(config)
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh(force: true) }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.refresh(force: true) }
    }

    func apply(_ new: Config) {
        config = new
        if !new.suggestionsEnabled { current = [] }
    }

    /// After switches etc.: at most every 20 s unless forced.
    func refresh(force: Bool = false) {
        guard config.suggestionsEnabled, !running else { return }
        guard force || Date().timeIntervalSince(lastRun) > 20 else { return }
        lastRun = Date()
        running = true
        let now = Date()
        let web = predictor.freshWebApps().map {
            Suggestions.webAppCandidate(id: $0.id, name: $0.name, newCount: $0.new, total: $0.total)
        }
        // WhatsApp's database is only touched off the main thread: macOS can hold file
        // access to another app's container while it asks "access data from other apps?",
        // which froze Flick's main thread (2026-09-27, after the signing change).
        let lastDB = lastDBChange
        let cached = conversations
        let sticky = Set(current.map(\.candidate.id))
        let cleared = dismissals.snapshot
        Task.detached(priority: .utility) { [weak self] in
            let started = Date()
            let dbChanged = WhatsAppDB.modified != lastDB
            let convs = dbChanged ? WhatsAppDB.recentConversations(now: now, window: Suggestions.replyWindow) : cached
            let modified = WhatsAppDB.modified
            let shown = { (c: Suggestions.Candidate) in !SuggestionDismissals.hides(c, in: cleared, now: now) }
            let replies = convs.compactMap { Suggestions.replyCandidate($0, now: now) }.filter(shown)
            let web = web.filter(shown)
            let pool = Array((replies + web).sorted { $0.localScore > $1.localScore }.prefix(12))
            let important = Suggestions.pick(pool, sticky: sticky)
            // Unread chats fill whatever slots are left: unless there's something more
            // important, suggest reading the message.
            let reads = convs.filter { !$0.isGroup }.compactMap { c in
                Suggestions.readCandidate(c, now: now).map { ($0, c.lastAt) }
            }.filter { shown($0.0) }
            let mentionCount = convs.filter(\.isGroup).count
            let picked = Suggestions.assemble(important: important, reads: reads)
            let readCount = reads.count
            let replyCount = replies.count
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.running = false
                self.conversations = convs
                self.lastDBChange = modified
                self.current = picked.map { Shown(candidate: $0.0, score: $0.1) }
                // Counts and kinds only, never names or text.
                Debug.log(String(format: "suggestions: %d replies (%d group mentions) + %d web considered, %d unread chats, %d shown in %.0f ms",
                                 replyCount, mentionCount, web.count, readCount, picked.count,
                                 Date().timeIntervalSince(started) * 1000))
            }
        }
    }

    /// Clears suggestion `i` until there's something new; the next one moves up.
    func dismiss(at i: Int) {
        guard current.indices.contains(i) else { return }
        let c = current.remove(at: i).candidate
        dismissals.dismiss(c)
        Debug.log("suggestion cleared: \(c.id.split(separator: ":").first ?? "")")
        refresh(force: true)
    }

    /// Runs a suggestion: opens the chat with the cursor ready, or the web app's tab.
    func run(_ candidate: Suggestions.Candidate, openSite: (WebAppRule) -> Void) {
        Debug.log("suggestion taken: \(candidate.id.split(separator: ":").first ?? "")")
        switch candidate.action {
        case let .openChat(_, name, phone):
            WhatsAppDriver.open(chatNamed: name, phone: phone)
            WhatsAppDriver.focusComposer(after: 0.8)
        case let .openWebApp(id):
            if predictor.hasWebTab(id) {
                predictor.switchTo(id, rank: 0)
            } else if let rule = WebAppRule.rule(forVirtualID: id) {
                openSite(rule)
            }
        }
        current.removeAll { $0.candidate.id == candidate.id }
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in self?.refresh(force: true) }
    }
}
