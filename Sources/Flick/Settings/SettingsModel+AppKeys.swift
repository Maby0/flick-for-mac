import AppKit
import FlickCore

extension SettingsModel {
    /// The default letter an app gets when you haven't set one (grey in Settings).
    func defaultKey(for bundleID: String) -> String? {
        config.appKeys[bundleID] == nil ? effectiveKeys[bundleID] : nil
    }

    /// Back to the first-letter default.
    func useDefaultKey(for bundleID: String) {
        config.appKeys[bundleID] = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.refreshStatus() }
    }

    func setKey(_ raw: String, for bundleID: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty {
            // Cleared: explicitly no key (a missing entry would bring the default back).
            config.appKeys = AppKeys.assign(nil, to: bundleID, in: config.appKeys)
            config.appKeys[bundleID] = ""
        } else if let letter = AppKeys.normalise(String(trimmed.suffix(1))) {
            config.appKeys = AppKeys.assign(letter, to: bundleID, in: config.appKeys)
        }
        // Anything else (j, k, digits) is ignored and the old letter stays.
    }

    func suggestKeys() {
        config.appKeys = AppKeys.suggest(for: keyApps.map { (bundleID: $0.id, name: $0.name) },
                                         existing: config.appKeys)
    }

    /// Every app back to its first-letter default.
    func clearKeys() { config.appKeys = [:] }
}
