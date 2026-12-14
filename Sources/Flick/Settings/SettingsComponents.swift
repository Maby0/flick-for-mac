import AppKit
import SwiftUI
import FlickCore

// Small building blocks shared by the settings panes.

enum SettingsPane: String, CaseIterable, Identifiable {
    case general, appKeys, webApps, ranking, insights, permissions
    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: return "General"
        case .appKeys: return "App keys"
        case .webApps: return "Web apps"
        case .ranking: return "Ranking"
        case .insights: return "Insights"
        case .permissions: return "Permissions"
        }
    }

    var subtitle: String {
        switch self {
        case .general: return "How you open Flick and move around it."
        case .appKeys: return "Give an app a letter. With the switcher open, press it to jump straight there."
        case .webApps: return "Chrome tabs that act like apps: a row when something new arrives, and one pick opens that tab."
        case .ranking: return "What decides which app comes first."
        case .insights: return "How well Flick is guessing, and what it has learned."
        case .permissions: return "What Flick can see, and why."
        }
    }

    var symbol: String {
        switch self {
        case .general: return "command"
        case .appKeys: return "character.cursor.ibeam"
        case .webApps: return "globe"
        case .ranking: return "slider.horizontal.3"
        case .insights: return "chart.bar.fill"
        case .permissions: return "lock.shield.fill"
        }
    }

    var tint: Color {
        switch self {
        case .general: return Color(red: 0.45, green: 0.47, blue: 0.53)
        case .appKeys: return Color(red: 0.07, green: 0.68, blue: 0.72)
        case .webApps: return Color(red: 0.26, green: 0.52, blue: 0.96)
        case .ranking: return Color(red: 0.16, green: 0.49, blue: 0.98)
        case .insights: return Color(red: 0.19, green: 0.72, blue: 0.42)
        case .permissions: return Color(red: 0.98, green: 0.58, blue: 0.13)
        }
    }
}

/// System Settings-style icon: white glyph on a coloured rounded square.
struct IconTile: View {
    let symbol: String
    let tint: Color
    var size: CGFloat = 22

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)
            .fill(LinearGradient(colors: [tint.opacity(0.85), tint], startPoint: .top, endPoint: .bottom))
            .frame(width: size, height: size)
            .overlay(
                Image(systemName: symbol)
                    .font(.system(size: size * 0.52, weight: .semibold))
                    .foregroundStyle(.white)
            )
            .shadow(color: tint.opacity(0.25), radius: 1, y: 0.5)
    }
}

/// A rounded group of rows, like a grouped Form section but fully styleable.
struct Card<Content: View>: View {
    var title: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .padding(.leading, 4)
            }
            VStack(spacing: 0) { content }
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color(nsColor: .controlBackgroundColor))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.07))
                )
        }
    }
}

struct Row<Control: View>: View {
    let title: String
    var subtitle: String?
    var divider = true
    @ViewBuilder var control: Control

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 16) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 13))
                    if let subtitle {
                        Text(subtitle)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 12)
                control
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            if divider { Divider().padding(.leading, 14) }
        }
    }
}

struct Keycap: View {
    let label: String
    var fontSize: CGFloat = 22
    var height: CGFloat = 52
    var minWidth: CGFloat = 52

    var body: some View {
        Text(label)
            .font(.system(size: fontSize, weight: .medium, design: .rounded))
            .foregroundStyle(.primary.opacity(0.85))
            .padding(.horizontal, height * 0.3)
            .frame(minWidth: minWidth, minHeight: height)
            .background(
                RoundedRectangle(cornerRadius: height * 0.2, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor))
                    .shadow(color: .black.opacity(0.18), radius: 0, y: height * 0.05)
                    .shadow(color: .black.opacity(0.08), radius: 4, y: 2)
            )
            .overlay(
                RoundedRectangle(cornerRadius: height * 0.2, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.1))
            )
    }
}

struct StatusPill: View {
    let text: String
    let color: Color

    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(text).font(.system(size: 11, weight: .medium))
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(Capsule().fill(color.opacity(0.14)))
        .foregroundStyle(color)
    }
}

/// Page header used at the top of every pane.
struct PaneHeader: View {
    let pane: SettingsPane

    var body: some View {
        HStack(spacing: 14) {
            IconTile(symbol: pane.symbol, tint: pane.tint, size: 40)
            VStack(alignment: .leading, spacing: 3) {
                Text(pane.title).font(.system(size: 22, weight: .bold))
                Text(pane.subtitle).font(.system(size: 12)).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

enum AppInfo {
    static func name(_ bundleID: String) -> String {
        if let rule = WebAppRule.rule(forVirtualID: bundleID) { return rule.name }
        if Predictor.isOtherWindow(bundleID) { return "\(name(Predictor.realApp(bundleID))) · other window" }
        return HistoryImportFlow.name(bundleID)
    }

    static func icon(_ bundleID: String) -> NSImage {
        if let rule = WebAppRule.rule(forVirtualID: bundleID) { return WebIcon.image(rule) }
        if Predictor.isOtherWindow(bundleID) { return icon(Predictor.realApp(bundleID)) }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            return NSWorkspace.shared.icon(forFile: url.path)
        }
        return NSImage(systemSymbolName: "app.dashed", accessibilityDescription: nil) ?? NSImage()
    }
}
