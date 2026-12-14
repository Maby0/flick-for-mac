import SwiftUI
import FlickCore

// MARK: - Permissions

struct PermissionsPane: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        Card {
            PermissionRow(symbol: "keyboard", tint: .gray, title: "Keyboard shortcut",
                          detail: "Works without any permission.", state: .notNeeded)
            PermissionRow(symbol: "accessibility", tint: .blue, title: "Accessibility",
                          detail: "Reads Dock badges and window titles, so a fresh Slack message can jump the queue.",
                          state: model.accessibilityGranted ? .granted : .missing(required: true)) {
                model.openPrivacyPane("Privacy_Accessibility")
            }
            PermissionRow(symbol: "globe", tint: Color(red: 0.26, green: 0.52, blue: 0.96),
                          title: "Automation: Google Chrome",
                          detail: model.chromeAutomation == .chromeNotRunning
                              ? "Reads your web apps' tab titles for unread counts. Chrome isn't running."
                              : "Reads your web apps' tab titles for unread counts, and opens those tabs.",
                          state: model.chromeAutomation == .allowed ? .granted
                              : model.chromeAutomation == .chromeNotRunning ? .notNeeded
                              : .missing(required: false)) {
                model.openPrivacyPane("Privacy_Automation")
            }
            PermissionRow(symbol: "internaldrive", tint: .orange, title: "Full Disk Access",
                          detail: "Optional. Lets Go to and suggestions see your WhatsApp chats (read on this Mac, never sent anywhere), and imports your app history once.",
                          state: model.fullDiskGranted ? .granted : .missing(required: false), divider: false) {
                model.openPrivacyPane("Privacy_AllFiles")
            }
        }
    }
}

private struct PermissionRow: View {
    enum State { case granted, notNeeded, missing(required: Bool) }

    let symbol: String
    let tint: Color
    let title: String
    let detail: String
    let state: State
    var divider = true
    var openTitle = "Open Settings…"
    var open: (() -> Void)?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                IconTile(symbol: symbol, tint: tint, size: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 13, weight: .medium))
                    Text(detail).font(.system(size: 11)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 12)
                switch state {
                case .granted: StatusPill(text: "Allowed", color: .green)
                case .notNeeded: StatusPill(text: "Not needed", color: .secondary)
                case let .missing(required):
                    VStack(alignment: .trailing, spacing: 6) {
                        StatusPill(text: required ? "Not allowed" : "Off", color: required ? .orange : .secondary)
                        if let open { Button(openTitle, action: open).controlSize(.small) }
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            if divider { Divider().padding(.leading, 56) }
        }
    }
}
