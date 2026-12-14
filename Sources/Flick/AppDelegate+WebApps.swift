import AppKit
import Carbon.HIToolbox
import FlickCore
import FlickMac

extension AppDelegate {
    /// Opens a web app's page in a new tab, in its Chrome profile if it has one (Chrome's
    /// --profile-directory; a running Chrome opens it in that profile's window).
    func openWebApp(_ rule: WebAppRule) {
        guard let profile = rule.profile else { return openSiteInChrome(rule.openURL) }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        p.arguments = ["-n", "-b", ChromeTabWatcher.chromeID, "--args", "--profile-directory=\(profile)", rule.openURL]
        try? p.run()
        Debug.log("opened a web app's page in its Chrome profile")
    }

    /// Opens a web app's page in a new Chrome tab (e.g. https://linkedin.com/feed).
    private func openSiteInChrome(_ address: String) {
        guard let url = URL(string: address) else { return }
        let cfg = NSWorkspace.OpenConfiguration()
        cfg.activates = true
        if let chrome = NSWorkspace.shared.urlForApplication(withBundleIdentifier: ChromeTabWatcher.chromeID) {
            NSWorkspace.shared.open([url], withApplicationAt: chrome, configuration: cfg)
        } else {
            NSWorkspace.shared.open(url)
        }
        Debug.log("opened a web app's page in a new tab (no suitable tab was open)")
    }
}
