import AppKit
import FlickCore

/// Fills and acts on the "Go to…" box. Destinations: WhatsApp chats (read through
/// Accessibility when the box opens), apps, and web apps. Matching is local
/// (`GoTo.rank`); nothing typed here leaves the Mac.
@MainActor
final class GoToController {
    let panel = GoToPanel()
    private var config: Config
    private let predictor: Predictor
    private let openSite: (WebAppRule) -> Void

    private var candidates: [GoTo.Candidate] = []
    private var icons: [String: NSImage] = [:]
    private var shown: [GoTo.Match] = []
    /// Phone digits for WhatsApp chats that have one, by candidate id.
    private var whatsAppPhones: [String: String] = [:]
    /// Installed apps (name, bundle id), read once in the background.
    private var appCatalogue: [(name: String, id: String)] = []

    init(config: Config, predictor: Predictor, openSite: @escaping (WebAppRule) -> Void) {
        self.config = config
        self.predictor = predictor
        self.openSite = openSite
        panel.onQuery = { [weak self] q in self?.update(q) }
        panel.onSubmit = { [weak self] i in self?.perform(i) }
        apply(config)
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let apps = Self.installedApps()
            DispatchQueue.main.async { self?.appCatalogue = apps }
        }
    }

    func apply(_ new: Config) {
        config = new
    }

    func toggle() {
        if panel.isVisible { return panel.dismiss() }
        buildCandidates()
        panel.show()
        // Every WhatsApp chat, from its database (names only), newest first. Falls back to
        // the chats loaded in WhatsApp's sidebar if the database can't be read.
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let stored = WhatsAppDB.chats()
            let fallback = stored.isEmpty && WhatsAppDriver.app != nil ? WhatsAppDriver.chats().map(\.name) : []
            DispatchQueue.main.async {
                guard let self else { return }
                var seen = Set<String>()
                var chats: [GoTo.Candidate] = []
                self.whatsAppPhones = [:]
                for c in stored where seen.insert(c.name).inserted {
                    let id = "wa:\(c.name)"
                    chats.append(GoTo.Candidate(id: id, title: c.name, kind: c.isGroup ? "WhatsApp group" : "WhatsApp chat"))
                    if let phone = c.phone { self.whatsAppPhones[id] = phone }
                }
                for name in fallback where seen.insert(name).inserted {
                    chats.append(GoTo.Candidate(id: "wa:\(name)", title: name, kind: "WhatsApp chat"))
                }
                self.candidates.removeAll { $0.id.hasPrefix("wa:") }
                self.candidates += chats
                Debug.log("go to: \(chats.count) WhatsApp chats (\(stored.isEmpty ? "sidebar" : "database"), "
                          + "\(self.whatsAppPhones.count) with a phone link)")
                self.update(self.panel.model.query)
            }
        }
    }

    private func buildCandidates() {
        var out: [GoTo.Candidate] = []
        var seen = Set<String>()
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            guard let id = app.bundleIdentifier, seen.insert(id).inserted, id != Bundle.main.bundleIdentifier else { continue }
            out.append(GoTo.Candidate(id: "app:\(id)", title: app.localizedName ?? id, kind: "App (open)"))
        }
        for app in appCatalogue where seen.insert(app.id).inserted {
            out.append(GoTo.Candidate(id: "app:\(app.id)", title: app.name, kind: "App"))
        }
        for site in config.webApps {
            out.append(GoTo.Candidate(id: "web:\(site.id)", title: site.name, kind: "Web app (\(site.host))"))
        }
        candidates = out
    }

    private func icon(for id: String) -> NSImage {
        if let cached = icons[id] { return cached }
        let image: NSImage
        if id.hasPrefix("wa:") || id.hasPrefix("wa-search:") {
            image = AppInfo.icon(WhatsAppDriver.bundleID)
        } else if id.hasPrefix("app:") {
            image = AppInfo.icon(String(id.dropFirst(4)))
        } else {
            image = AppInfo.icon(id)
        }
        icons[id] = image
        return image
    }

    // MARK: Matching

    private func update(_ query: String) {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else {
            shown = []
            panel.model.status = nil
            return panel.setRows([])
        }
        shown = GoTo.rank(q, candidates)
        render(q)
    }

    private func render(_ q: String, keepSelection: Bool = false) {
        var rows = shown.map { m -> GoToRow in
            GoToRow(id: m.candidate.id, title: m.candidate.title, subtitle: subtitle(m.candidate),
                    icon: icon(for: m.candidate.id))
        }
        if WhatsAppDriver.app != nil || !whatsAppPhones.isEmpty {
            rows.append(GoToRow(id: "wa-search:\(q)", title: "Search WhatsApp for “\(q)”",
                                subtitle: "Opens the best match, or leaves the search open",
                                icon: icon(for: "wa-search:")))
        }
        panel.setRows(Array(rows.prefix(8)), keepSelection: keepSelection)
    }

    private func subtitle(_ c: GoTo.Candidate) -> String {
        if c.id.hasPrefix("wa:") { return c.kind }
        if c.id.hasPrefix("web:") { return c.kind }
        return c.kind == "App (open)" ? "App · open" : "App"
    }

    // MARK: Acting

    private func perform(_ index: Int) {
        guard panel.model.rows.indices.contains(index) else { return }
        let id = panel.model.rows[index].id
        Debug.log("go to: \(id.split(separator: ":").first ?? "")")
        if id.hasPrefix("wa-search:") {
            WhatsAppDriver.search(String(id.dropFirst("wa-search:".count)))
        } else if id.hasPrefix("wa:") {
            WhatsAppDriver.open(chatNamed: String(id.dropFirst(3)), phone: whatsAppPhones[id])
        } else if id.hasPrefix("web:") {
            if predictor.hasWebTab(id) {
                predictor.switchTo(id, rank: 0)
            } else if let rule = WebAppRule.rule(forVirtualID: id) {
                openSite(rule)
            }
        } else if id.hasPrefix("app:") {
            let bundleID = String(id.dropFirst(4))
            if NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first != nil {
                predictor.switchTo(bundleID, rank: 0)
            } else if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
                let cfg = NSWorkspace.OpenConfiguration()
                cfg.activates = true
                NSWorkspace.shared.openApplication(at: url, configuration: cfg)
            }
        }
    }

    nonisolated private static func installedApps() -> [(name: String, id: String)] {
        let fm = FileManager.default
        let dirs = ["/Applications", "/Applications/Utilities", "/System/Applications",
                    "/System/Applications/Utilities", fm.homeDirectoryForCurrentUser.path + "/Applications"]
        var out: [(String, String)] = []
        for dir in dirs {
            for item in (try? fm.contentsOfDirectory(atPath: dir)) ?? [] where item.hasSuffix(".app") {
                guard let id = Bundle(path: dir + "/" + item)?.bundleIdentifier else { continue }
                out.append((String(item.dropLast(4)), id))
            }
        }
        return out
    }
}
