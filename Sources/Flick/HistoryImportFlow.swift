import AppKit
import FlickCore
import FlickMac

/// "Import app history…": check Full Disk Access, read macOS usage history off the
/// main thread, write an aggregate-only preview file, then ask before importing.
/// Nothing read here is sent anywhere; the habit model it feeds is local.
@MainActor
final class HistoryImportFlow {
    private let predictor: Predictor
    let previewURL: URL
    /// The settings window when it's open: dialogs attach to it as sheets so they
    /// can't end up hidden behind other apps (a menu-bar app's own app-modal alerts
    /// don't reliably come to the front on macOS 14+).
    var hostWindow: () -> NSWindow? = { nil }
    /// Progress text for the settings UI; nil when idle.
    var onStatus: (String?) -> Void = { _ in }
    private var running = false
    private var accessWatch: Timer?

    init(predictor: Predictor, supportDir: URL) {
        self.predictor = predictor
        self.previewURL = supportDir.appendingPathComponent("import-preview.txt")
    }

    func start() {
        guard !running else { return Debug.log("import: already running") }
        NSApp.activate()
        let access = Self.hasFullDiskAccess()
        Debug.log("import: start, full disk access=\(access), host window=\(hostWindow() != nil)")
        guard access else { return askForFullDiskAccess() }

        running = true
        onStatus("Reading your app history…")
        let cutoff = predictor.firstLiveEventTime
        Task.detached(priority: .userInitiated) {
            let started = Date()
            let sources = [BiomeReader.read(), KnowledgeCReader.read()]
            let preview = HistoryImport.preview(sources, before: cutoff)
            let summary = sources.map { "\($0.name): \($0.spans.count) spans [\($0.diagnostics.joined(separator: "; "))]" }
            await MainActor.run {
                Debug.log(String(format: "import: read in %.1f s · ", Date().timeIntervalSince(started))
                          + summary.joined(separator: " | ") + " · \(preview.events.count) switches")
                self.running = false
                self.onStatus(nil)
                self.present(preview)
            }
        }
    }

    /// Shows an alert as a sheet on the settings window if it's open, else app-modal.
    private func show(_ alert: NSAlert, then handle: @escaping (NSApplication.ModalResponse) -> Void) {
        if let window = hostWindow(), window.isVisible {
            window.makeKeyAndOrderFront(nil)
            alert.beginSheetModal(for: window, completionHandler: handle)
        } else {
            NSApp.activate()
            handle(alert.runModal())
        }
    }

    /// Both stores are TCC-protected; a permission error (not "missing") on both
    /// means Flick hasn't been granted Full Disk Access.
    nonisolated static func hasFullDiskAccess() -> Bool {
        func denied(_ path: String, directory: Bool) -> Bool {
            do {
                if directory {
                    _ = try FileManager.default.contentsOfDirectory(atPath: path)
                } else {
                    try FileHandle(forReadingFrom: URL(fileURLWithPath: path)).close()
                }
                return false
            } catch {
                let ns = error as NSError
                let posix = (ns.userInfo[NSUnderlyingErrorKey] as? NSError)?.code
                return ns.code == NSFileReadNoPermissionError || posix == Int(EPERM) || posix == Int(EACCES)
            }
        }
        return !(denied(BiomeReader.defaultDir.path, directory: true)
            && denied(KnowledgeCReader.defaultURL.path, directory: false))
    }

    private func askForFullDiskAccess() {
        let alert = NSAlert()
        alert.messageText = "Allow Flick to read your app history?"
        alert.informativeText = """
        macOS keeps a record of which app was in focus (part of Screen Time). Flick can learn \
        your habits from it straight away instead of starting from scratch.

        Reading it needs Full Disk Access. The history stays on this Mac.

        In the list that opens, turn on Flick. The import carries on by itself once it's allowed.
        """
        alert.addButton(withTitle: "Open Settings")
        alert.addButton(withTitle: "Cancel")
        show(alert) { response in
            Debug.log("import: full disk access prompt answered \(response.rawValue)")
            if response == .alertFirstButtonReturn {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!)
                self.continueOnceAllowed()
            }
        }
    }

    /// After sending the user to System Settings, carry on by ourselves as soon as
    /// access is granted, rather than making them come back and click Import again.
    /// Gives up quietly after 3 minutes.
    private func continueOnceAllowed() {
        accessWatch?.invalidate()
        onStatus("Waiting for Full Disk Access…")
        let deadline = Date().addingTimeInterval(180)
        accessWatch = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self else { return timer.invalidate() }
                if Self.hasFullDiskAccess() {
                    timer.invalidate()
                    Debug.log("import: access granted, continuing")
                    self.onStatus(nil)
                    self.start()
                } else if Date() > deadline {
                    timer.invalidate()
                    self.onStatus(nil)
                }
            }
        }
    }

    private func present(_ preview: HistoryImport.Preview) {
        try? preview.render().write(to: previewURL, atomically: true, encoding: .utf8)

        let alert = NSAlert()
        alert.messageText = preview.events.isEmpty ? "No app history found" : "Import app history?"
        var text = preview.shortSummary
        let pairs = preview.topPairs.prefix(5)
        if !pairs.isEmpty {
            text += "\n\nMost common switches:\n" + pairs.map {
                "\(Self.name($0.from)) → \(Self.name($0.to))  (\($0.count))"
            }.joined(separator: "\n")
        }
        alert.informativeText = text
        if !preview.events.isEmpty { alert.addButton(withTitle: "Import") }
        alert.addButton(withTitle: "Show Details")
        alert.addButton(withTitle: preview.events.isEmpty ? "Close" : "Cancel")

        let offset = preview.events.isEmpty ? 1 : 0
        show(alert) { [self] response in
            let choice = response.rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue + offset
            Debug.log("import: preview answered \(["import", "details", "cancel"][min(choice, 2)])")
            switch choice {
            case 0:
                predictor.replaceImportedHistory(preview.events)
                onStatus("Imported \(preview.events.count.formatted()) switches")
            case 1: NSWorkspace.shared.open(previewURL)
            default: break
            }
        }
    }

    nonisolated static func name(_ bundleID: String) -> String {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return bundleID }
        return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }
}

/// Spotlight's per-app last-used date and use count: a cold-start prior that needs
/// no permission at all.
@MainActor
final class SpotlightSeed {
    private var query: NSMetadataQuery?
    private var observer: NSObjectProtocol?

    func run(_ completion: @escaping (_ lastUsed: [String: Date], _ useCounts: [String: Double]) -> Void) {
        let q = NSMetadataQuery()
        q.predicate = NSPredicate(format: "kMDItemContentType == 'com.apple.application-bundle'")
        q.searchScopes = [NSMetadataQueryLocalComputerScope]
        observer = NotificationCenter.default.addObserver(forName: .NSMetadataQueryDidFinishGathering,
                                                          object: q, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                q.disableUpdates()
                var lastUsed: [String: Date] = [:]
                var counts: [String: Double] = [:]
                for case let item as NSMetadataItem in q.results {
                    guard let id = item.value(forAttribute: kMDItemCFBundleIdentifier as String) as? String else { continue }
                    if let d = item.value(forAttribute: kMDItemLastUsedDate as String) as? Date {
                        lastUsed[id] = max(d, lastUsed[id] ?? .distantPast)
                    }
                    if let n = item.value(forAttribute: "kMDItemUseCount") as? NSNumber {
                        counts[id, default: 0] += n.doubleValue
                    }
                }
                q.stop()
                if let o = self?.observer { NotificationCenter.default.removeObserver(o) }
                self?.query = nil
                completion(lastUsed, counts)
            }
        }
        query = q
        q.start()
    }
}
