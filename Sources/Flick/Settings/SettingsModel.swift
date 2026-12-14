import AppKit
import ServiceManagement
import FlickCore

/// State behind the settings window. Edits the config file and saves + applies it live
/// after a short debounce.
@MainActor
final class SettingsModel: ObservableObject {
    struct Transition: Identifiable {
        let from: String
        let to: String
        let count: Int
        var id: String { from + ">" + to }
    }

    @Published var config: Config { didSet { scheduleSave() } }
    @Published var shortcutStatus = ""
    @Published var stats = Stats()
    @Published var liveCount = 0
    @Published var importedCount = 0
    @Published var transitions: [Transition] = []
    @Published var accessibilityGranted = false
    @Published var fullDiskGranted = false
    @Published var launchAtLogin = false
    @Published var importStatus: String?
    @Published var chromeAutomation: ChromeTabWatcher.Automation = .chromeNotRunning
    /// Apps offered in the App keys pane: lettered ones, then most used, then running.
    @Published var keyApps: [KeyApp] = []

    struct KeyApp: Identifiable {
        let id: String
        let name: String
    }

    var saveEnabled = true
    private var saveTask: Task<Void, Never>?
    private let onApply: (Config) -> Void
    private let onImport: () -> Void
    private let liveLog: EventLog
    private let importedLog: EventLog
    private let shortcutStatusSource: () -> String
    /// Effective App keys including first-letter defaults (from the predictor).
    private let autoKeysSource: () -> [String: String]
    @Published var effectiveKeys: [String: String] = [:]

    init(liveLog: EventLog, importedLog: EventLog,
         shortcutStatus: @escaping () -> String,
         autoKeys: @escaping () -> [String: String] = { [:] },
         onApply: @escaping (Config) -> Void, onImport: @escaping () -> Void) {
        let file = Config.load()
        self.config = file
        self.liveLog = liveLog
        self.importedLog = importedLog
        self.shortcutStatusSource = shortcutStatus
        self.autoKeysSource = autoKeys
        self.onApply = onApply
        self.onImport = onImport
        refresh()
    }

    // MARK: Derived

    var modifierSymbol: String {
        switch config.hotkeyModifier {
        case "control": return "⌃"
        case "command": return "⌘"
        default: return "⌥"
        }
    }

    var keyLabel: String { config.hotkeyKey == "tab" ? "tab" : "space" }

    /// A heads-up for shortcuts that collide with, or replace, a macOS one.
    var shortcutNote: (warning: Bool, text: String)? {
        switch (config.hotkeyModifier, config.hotkeyKey) {
        case ("command", "tab"):
            return (false, "Replaces the macOS app switcher while Flick is running. Quitting Flick gives it back.")
        case ("command", "space"):
            return (true, "⌘Space opens Spotlight, so this won't register. Pick another combination.")
        case ("control", "space"):
            return (true, "⌃Space switches input source if you have more than one keyboard layout.")
        default:
            return nil
        }
    }

    var accuracyDelta: Double { stats.predictedAccuracy - stats.recencyAccuracy }

    // MARK: Actions

    /// Cheap: permissions and status only. Run on a timer while the window is open.
    func refreshStatus() {
        accessibilityGranted = AXIsProcessTrusted()
        fullDiskGranted = HistoryImportFlow.hasFullDiskAccess()
        launchAtLogin = SMAppService.mainApp.status == .enabled
        chromeAutomation = ChromeTabWatcher.automationStatus()
        shortcutStatus = shortcutStatusSource()
        effectiveKeys = autoKeysSource()
    }

    /// Everything, including reading the event logs. On open and on pane change.
    func refresh() {
        refreshStatus()

        let live = liveLog.readAll()
        let imported = importedLog.readAll()
        stats = Stats.compute(live)
        liveCount = live.count
        importedCount = imported.count
        var counts: [String: Int] = [:]
        for e in imported + live {
            guard let from = e.from else { continue }
            counts[from + "\u{1F}" + e.to, default: 0] += 1
        }
        transitions = counts.sorted { $0.value > $1.value }.prefix(6).map {
            let p = $0.key.split(separator: "\u{1F}")
            return Transition(from: String(p[0]), to: String(p[1]), count: $0.value)
        }

        var uses: [String: Int] = [:]
        for e in imported + live { uses[e.to, default: 0] += 1 }
        let running = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }.compactMap(\.bundleIdentifier)
        var ids = Array(config.appKeys.keys).sorted { (config.appKeys[$0] ?? "") < (config.appKeys[$1] ?? "") }
        ids += uses.sorted { $0.value > $1.value }.prefix(20).map(\.key)
        ids += running
        ids += config.webApps.map(\.rule.virtualID)
        var seen: Set<String> = [Bundle.main.bundleIdentifier ?? "com.flickformac.Flick"]
        // Only real apps: skip macOS helpers in CoreServices (UserNotificationCenter,
        // loginwindow…) that show up in imported history, but keep Finder.
        func isUserApp(_ id: String) -> Bool {
            if WebAppRule.isVirtual(id) { return true }
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return false }
            return id == "com.apple.finder" || !url.path.hasPrefix("/System/Library/CoreServices/")
        }
        keyApps = ids.filter { seen.insert($0).inserted && isUserApp($0) }
            .prefix(28)
            .map { KeyApp(id: $0, name: AppInfo.name($0)) }
    }

    func importHistory() { onImport() }

    func openEventLog() {
        NSWorkspace.shared.activateFileViewerSelecting([liveLog.url])
    }

    private func scheduleSave() {
        guard saveEnabled else { return }
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            guard let self, !Task.isCancelled else { return }
            do {
                try self.config.save()
            } catch {
                NSLog("Flick: saving config: \(error)")
            }
            self.onApply(self.config)
            self.shortcutStatus = self.shortcutStatusSource()
        }
    }
}
