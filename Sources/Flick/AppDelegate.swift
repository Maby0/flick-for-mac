import AppKit
import Carbon.HIToolbox
import FlickCore
import FlickMac

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    var config = Config()
    var log: EventLog!
    var predictor: Predictor!
    let panel = SwitcherPanel()
    var hotkey: Hotkey?
    private let badges = DockBadgeReader()
    var statusItem: NSStatusItem!
    var modifierFlags: NSEvent.ModifierFlags = .option
    var importFlow: HistoryImportFlow!
    private var importedLog: EventLog!
    var settings: SettingsWindowController!
    private var settingsModel: SettingsModel!
    private let spotlight = SpotlightSeed()
    var tabWatcher: ChromeTabWatcher!
    var goTo: GoToController!
    var suggestions: SuggestionEngine!
    var goToHotkey: Hotkey?
    /// Window counts per process for the "⧉2" hint, refreshed off the ⌘Tab path
    /// (a CGWindowList call is ~4 ms warm, ~50 ms cold).
    var windowCounts: [pid_t: Int] = [:]
    var fullScreenPIDs: Set<pid_t> = []
    private var windowCountTimer: Timer?
    var cmdTab: CommandTabTap?
    var shortcutStatus = ""
    /// App icons never change while an app runs; fetching them is the slow part of
    /// building the list, so keep them.
    var iconCache: [String: NSImage] = [:]

    /// Windows of apps with more than one (plus the app you're in), front to back, kept
    /// up to date in the background (AX is too slow for the ⌘Tab path). Chrome profiles
    /// per window are looked up once (an AX walk) and remembered.
    var windowCache: [pid_t: [AppWindowRef]] = [:]
    var chromeProfileCache: [CGWindowID: String] = [:]
    /// Windows by last use, most recent first (focus changes Flick has seen).
    var windowMRU: [CGWindowID] = []

    private var focusTimer: Timer?
    var lastFocus: (pid: pid_t, wid: CGWindowID)?

    var refreshingWindows = false
    var annotatingProfiles = false

    static let supportDir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Flick")

    func applicationDidFinishLaunching(_ notification: Notification) {
        // If a previous run crashed while holding ⌘Tab, give it back first.
        CommandTabTap.setNativeSwitcher(enabled: true)
        Debug.log("launch: cross-Space window focus available=\(SkyLight.canFocusAcrossSpaces)")
        config = Config.load()
        WebAppRule.active = config.webApps.map(\.rule) // before anything names web apps
        log = EventLog(url: Self.supportDir.appendingPathComponent("events.jsonl"))
        importedLog = EventLog(url: Self.supportDir.appendingPathComponent("imported.jsonl"))
        predictor = Predictor(config: config, log: log, importedLog: importedLog)
        importFlow = HistoryImportFlow(predictor: predictor, supportDir: Self.supportDir)
        settingsModel = SettingsModel(
            liveLog: log, importedLog: importedLog,
            shortcutStatus: { [weak self] in self?.shortcutStatus ?? "" },
            autoKeys: { [weak self] in self?.predictor.appKeys ?? [:] },
            onApply: { [weak self] in self?.apply($0) },
            onImport: { [weak self] in self?.importFlow.start() })

        if let i = CommandLine.arguments.firstIndex(of: "--snapshot-switcher"), i + 1 < CommandLine.arguments.count {
            SwitcherPanel.snapshot(to: URL(fileURLWithPath: CommandLine.arguments[i + 1]))
            exit(0)
        }
        if let i = CommandLine.arguments.firstIndex(of: "--snapshot-settings"), i + 1 < CommandLine.arguments.count {
            settingsModel.saveEnabled = false
            SettingsWindowController.snapshot(model: settingsModel, to: URL(fileURLWithPath: CommandLine.arguments[i + 1]))
            exit(0)
        }
        settings = SettingsWindowController(model: settingsModel)
        importFlow.hostWindow = { [weak self] in self?.settings.window }
        importFlow.onStatus = { [weak settingsModel] status in
            settingsModel?.importStatus = status
            if status == nil || status?.hasPrefix("Imported") == true { settingsModel?.refresh() }
        }
        spotlight.run { [weak self] lastUsed, counts in
            self?.predictor.seedFromSpotlight(lastUsed: lastUsed, useCounts: counts)
        }

        tabWatcher = ChromeTabWatcher(rules: WebAppRule.active, supportDir: Self.supportDir)
        tabWatcher.onUpdate = { [weak self] tabs in self?.predictor.updateWebTabs(tabs) }
        predictor.activateWebTab = { [weak self] tab in self?.tabWatcher.activate(tab) ?? false }
        predictor.openWebPage = { [weak self] rule in self?.openWebApp(rule) }
        if config.browserTabs { tabWatcher.start() }

        goTo = GoToController(config: config, predictor: predictor) { [weak self] rule in
            self?.openWebApp(rule)
        }
        registerGoToHotkey()
        suggestions = SuggestionEngine(config: config, predictor: predictor)
        panel.onSuggestion = { [weak self] i in
            guard let self, self.suggestions.current.indices.contains(i) else { return }
            self.suggestions.run(self.suggestions.current[i].candidate) { rule in self.openWebApp(rule) }
        }

        panel.onDismissSuggestion = { [weak self] i in self?.suggestions.dismiss(at: i) }
        panel.onConfirm = { [weak self] id, rank in self?.confirmRow(id, rank: rank) }
        panel.onLetter = { [weak self] letter in self?.jump(toLetter: letter) ?? false }
        panel.onAssign = { [weak self] id, letter in
            guard let self else { return }
            let keys = AppKeys.assign(letter, to: id, in: self.settingsModel.config.appKeys)
            self.settingsModel.config.appKeys = keys // saves and applies
            self.config.appKeys = keys
            self.predictor.apply(self.config)
            self.panel.setKeys(self.predictor.appKeys)
        }

        registerHotkey()

        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            MainActor.assumeIsolated {
                self?.predictor.appActivated(app)
                if app.bundleIdentifier != ChromeTabWatcher.chromeID { self?.tabWatcher.pollNow() }
                self?.refreshWindowCounts()
                self?.suggestions.refresh()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { self?.checkFocusedWindow() }
            }
        }
        refreshWindowCounts()
        windowCountTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshWindowCounts() }
        }
        // Moving between windows of one app (a WhatsApp call and its chat window) raises no
        // app switch; watch the focused window so ⌘Tab can toggle between them.
        focusTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkFocusedWindow() }
        }
        center.addObserver(forName: NSWorkspace.didDeactivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            MainActor.assumeIsolated { self?.predictor.appDeactivated(app) }
        }
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.predictor.appsChanged() }
            }
        }

        // Accessibility powers window titles and Dock badges. The switcher still
        // works without it, on habits and recency alone.
        _ = AX.isTrusted(prompt: true)
        badges.onChange = { [weak self] labels in
            MainActor.assumeIsolated { self?.predictor.updateBadges(labels) }
        }
        badges.start()

        setUpStatusItem()
    }

    func applicationWillTerminate(_ notification: Notification) {
        cmdTab?.stop()
        CommandTabTap.setNativeSwitcher(enabled: true)
    }
}
