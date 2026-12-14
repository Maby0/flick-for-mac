import AppKit
import FlickCore

extension SettingsModel {
    // MARK: Web apps

    /// Presets not already added (matched by host), for one-click adding.
    var availablePresets: [WebAppSite] {
        let have = Set(config.webApps.map { $0.host + ($0.path ?? "") })
        return WebAppSite.presets.filter { !have.contains($0.host + ($0.path ?? "")) }
    }

    func addPreset(_ site: WebAppSite) {
        guard !config.webApps.contains(where: { ($0.host == site.host && $0.path == site.path) || $0.id == site.id }) else { return }
        config.webApps.append(site)
        refresh()
    }

    /// Returns an error message, or nil when added.
    func addSite(name: String, host: String, color: NSColor) -> String? {
        guard var site = WebAppSite.make(name: name, host: host, color: Self.hex(color)) else {
            return "Enter a site address like youtube.com"
        }
        if config.webApps.contains(where: { $0.host == site.host && $0.path == site.path }) {
            return "\(site.host)\(site.path ?? "") is already in the list"
        }
        while config.webApps.contains(where: { $0.id == site.id }) { site.id += "-2" }
        config.webApps.append(site)
        refresh()
        return nil
    }

    func removeSite(_ id: String) {
        config.webApps.removeAll { $0.id == id }
        config.appKeys["web:\(id)"] = nil
        refresh()
    }

    /// Chrome profiles, for the per-site profile menu (only shown with 2+).
    var chromeProfiles: [ChromeProfiles.Profile] { ChromeProfiles.profiles() }

    func setProfile(_ dir: String?, for id: String) {
        guard let i = config.webApps.firstIndex(where: { $0.id == id }) else { return }
        config.webApps[i].profile = dir
    }

    func setAlwaysShow(_ on: Bool, for id: String) {
        guard let i = config.webApps.firstIndex(where: { $0.id == id }) else { return }
        config.webApps[i].alwaysShow = on
    }

    static func hex(_ color: NSColor) -> String {
        let c = color.usingColorSpace(.sRGB) ?? .gray
        return String(format: "#%02X%02X%02X", Int(c.redComponent * 255), Int(c.greenComponent * 255),
                      Int(c.blueComponent * 255))
    }
}
