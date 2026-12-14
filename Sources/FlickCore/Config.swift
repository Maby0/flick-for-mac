import Foundation

/// ~/.config/flick/config.json. Every field is optional in the file.
public struct Config: Codable, Sendable {
    /// Modifier held with Space to open the panel: "option", "control" or "command".
    public var hotkeyModifier: String = "option"
    /// Key pressed with the modifier: "space" or "tab". ⌘Tab replaces the macOS
    /// switcher (see CommandTabTap).
    public var hotkeyKey: String = "space"
    /// Main list order: "recent" = most recently used first, exactly like ⌘Tab (default
    /// since 2026-09-26: on switches made outside Flick, plain recency beat the
    /// prediction), or "predicted" = habits + badges.
    public var listOrder: String = "recent"
    /// Releasing the modifier confirms the selection, like Cmd-Tab.
    public var releaseToConfirm: Bool = true
    /// How long the modifier must be held before the panel appears. Quicker
    /// tap-and-release switches go straight to the top guess without showing it.
    /// AltTab's default is also 100 ms.
    public var panelDelayMs: Int = 100
    /// Bundle ID → letter to jump to that app from the open panel (see AppKeys).
    public var appKeys: [String: String] = [:]
    /// Offer Chrome tabs of web apps (LinkedIn, Gmail, WhatsApp Web) as rows. Needs Automation permission for Chrome.
    public var browserTabs: Bool = true
    /// "Go to…" box (⌥Space by default): jump to a WhatsApp chat, an app or a site by name.
    public var goToEnabled: Bool = true
    /// Modifier held with Space for Go to: "option" or "control".
    public var goToModifier: String = "option"
    /// Suggestions pane beside the switcher ("Reply to Alex", "LinkedIn: 3 new").
    public var suggestionsEnabled: Bool = true
    /// Sites whose Chrome tabs Flick watches (Settings → Web apps).
    public var webApps: [WebAppSite] = WebAppSite.defaults
    public var weights: RankerWeights = RankerWeights()

    public init() {}

    /// ~/.config/flick/config.json on macOS/Linux; %APPDATA%\\Flick\\config.json on Windows.
    public static let defaultURL: URL = {
        #if os(Windows)
        let base = ProcessInfo.processInfo.environment["APPDATA"].map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.homeDirectoryForCurrentUser
        return base.appendingPathComponent("Flick/config.json")
        #else
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".config/flick/config.json")
        #endif
    }()

    public static func load(from url: URL = defaultURL) -> Config {
        guard let data = try? Data(contentsOf: url) else { return Config() }
        return (try? JSONDecoder().decode(Config.self, from: data)) ?? Config()
    }

    public func save(to url: URL = defaultURL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encoder.encode(self).write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Config()
        hotkeyModifier = try c.decodeIfPresent(String.self, forKey: .hotkeyModifier) ?? d.hotkeyModifier
        hotkeyKey = try c.decodeIfPresent(String.self, forKey: .hotkeyKey) ?? d.hotkeyKey
        releaseToConfirm = try c.decodeIfPresent(Bool.self, forKey: .releaseToConfirm) ?? d.releaseToConfirm
        listOrder = try c.decodeIfPresent(String.self, forKey: .listOrder) ?? d.listOrder
        panelDelayMs = try c.decodeIfPresent(Int.self, forKey: .panelDelayMs) ?? d.panelDelayMs
        appKeys = try c.decodeIfPresent([String: String].self, forKey: .appKeys) ?? d.appKeys
        browserTabs = try c.decodeIfPresent(Bool.self, forKey: .browserTabs) ?? d.browserTabs
        webApps = try c.decodeIfPresent([WebAppSite].self, forKey: .webApps) ?? d.webApps
        goToEnabled = try c.decodeIfPresent(Bool.self, forKey: .goToEnabled) ?? d.goToEnabled
        goToModifier = try c.decodeIfPresent(String.self, forKey: .goToModifier) ?? d.goToModifier
        suggestionsEnabled = try c.decodeIfPresent(Bool.self, forKey: .suggestionsEnabled) ?? d.suggestionsEnabled
        weights = try c.decodeIfPresent(RankerWeights.self, forKey: .weights) ?? d.weights
    }
}
