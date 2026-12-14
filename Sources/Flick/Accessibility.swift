import AppKit
import ApplicationServices

/// Accessibility API reads. All of these can block on a slow app, so they run off
/// the main thread with short messaging timeouts.
enum AX {
    static func isTrusted(prompt: Bool) -> Bool {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        return AXIsProcessTrustedWithOptions([key: prompt] as CFDictionary)
    }

    static func focusedWindowTitle(pid: pid_t) -> String? {
        guard AXIsProcessTrusted() else { return nil }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.1)
        guard let window: AXUIElement = attribute(app, kAXFocusedWindowAttribute) else { return nil }
        return attribute(window, kAXTitleAttribute)
    }

    static func attribute<T>(_ element: AXUIElement, _ name: String) -> T? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value as? T
    }
}

/// Polls the Dock's accessibility tree for unread badges (the red "3" on Slack).
/// macOS has no public API for reading other apps' notifications; badges are the
/// reliable, permission-light signal.
final class DockBadgeReader {
    var onChange: (([String: String]) -> Void)?

    private let queue = DispatchQueue(label: "flick.badges", qos: .utility)
    private var timer: DispatchSourceTimer?
    /// nil until the first poll, so the launch state is always delivered.
    private var last: [String: String]?
    private var bundleIDs: [URL: String] = [:]

    func start(interval: TimeInterval = 1.5) {
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now(), repeating: interval, leeway: .milliseconds(250))
        t.setEventHandler { [weak self] in self?.poll() }
        t.resume()
        timer = t
    }

    private func poll() {
        guard AXIsProcessTrusted(),
              let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first
        else { return }
        let root = AXUIElementCreateApplication(dock.processIdentifier)
        AXUIElementSetMessagingTimeout(root, 0.2)

        var badges: [String: String] = [:]
        let lists: [AXUIElement] = AX.attribute(root, kAXChildrenAttribute) ?? []
        for list in lists {
            let items: [AXUIElement] = AX.attribute(list, kAXChildrenAttribute) ?? []
            for item in items {
                guard let label: String = AX.attribute(item, "AXStatusLabel"), !label.isEmpty,
                      let url: URL = AX.attribute(item, kAXURLAttribute),
                      let id = bundleID(for: url)
                else { continue }
                badges[id] = label
            }
        }
        guard badges != last else { return }
        last = badges
        DispatchQueue.main.async { [weak self] in self?.onChange?(badges) }
    }

    private func bundleID(for url: URL) -> String? {
        if let cached = bundleIDs[url] { return cached }
        let id = Bundle(url: url)?.bundleIdentifier
        if let id { bundleIDs[url] = id }
        return id
    }
}
