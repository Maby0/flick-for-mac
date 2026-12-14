import SwiftUI
import FlickCore

// MARK: - General

struct GeneralPane: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            HotkeyHero(symbol: model.modifierSymbol, key: model.keyLabel,
                       releaseToConfirm: model.config.releaseToConfirm)

            Card(title: "SHORTCUT") {
                Row(title: "Modifier key") {
                    Picker("", selection: $model.config.hotkeyModifier) {
                        Text("⌥ Option").tag("option")
                        Text("⌃ Control").tag("control")
                        Text("⌘ Command").tag("command")
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                }
                Row(title: "Key", divider: model.shortcutNote == nil) {
                    Picker("", selection: $model.config.hotkeyKey) {
                        Text("Space").tag("space")
                        Text("Tab").tag("tab")
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                }
                if let note = model.shortcutNote {
                    VStack(alignment: .leading, spacing: 0) {
                        Label(note.text, systemImage: note.warning ? "exclamationmark.triangle.fill" : "info.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(note.warning ? Color.orange : Color.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, 14)
                            .padding(.bottom, 10)
                        Divider().padding(.leading, 14)
                    }
                }
                Row(title: "Release to switch",
                    subtitle: "Let go of \(model.modifierSymbol) to jump to the highlighted app, like Cmd-Tab.",
                    divider: model.config.releaseToConfirm) {
                    Toggle("", isOn: $model.config.releaseToConfirm).toggleStyle(.switch).labelsHidden()
                }
                if model.config.releaseToConfirm {
                    Row(title: "Show the list after",
                        subtitle: "Quicker taps switch straight to the top guess without showing it.",
                        divider: false) {
                        HStack(spacing: 10) {
                            Slider(value: Binding(get: { Double(model.config.panelDelayMs) },
                                                  set: { model.config.panelDelayMs = Int(($0 / 10).rounded()) * 10 }),
                                   in: 0...300)
                                .tint(SettingsPane.general.tint)
                                .frame(width: 160)
                            Text(model.config.panelDelayMs == 0 ? "instant" : "\(model.config.panelDelayMs) ms")
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .frame(width: 56, alignment: .trailing)
                        }
                    }
                }
            }

            Card(title: "GO TO…") {
                Row(title: "Go to…", subtitle: "Type a name to jump to a WhatsApp chat, an app or a web app.") {
                    Toggle("", isOn: $model.config.goToEnabled).toggleStyle(.switch).labelsHidden()
                }
                Row(title: "Shortcut", divider: false) {
                    Picker("", selection: $model.config.goToModifier) {
                        Text("⌥ Space").tag("option")
                        Text("⌃ Space").tag("control")
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                    .disabled(!model.config.goToEnabled)
                }
            }

            Card(title: "SUGGESTIONS") {
                Row(title: "Suggestions beside the switcher",
                    subtitle: "Things worth doing now, e.g. reply to someone waiting on you. ⌘Tab, then → to pick one.",
                    divider: false) {
                    Toggle("", isOn: $model.config.suggestionsEnabled).toggleStyle(.switch).labelsHidden()
                }
            }

            Card(title: "LIST") {
                Row(title: "Order",
                    subtitle: model.config.listOrder == "predicted"
                        ? "Your habits and notifications decide the order."
                        : "Most recently used first, exactly like ⌘Tab.",
                    divider: false) {
                    Picker("", selection: $model.config.listOrder) {
                        Text("Most recent").tag("recent")
                        Text("Predicted").tag("predicted")
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                }
            }

            Card(title: "STARTUP") {
                Row(title: "Open at login", divider: false) {
                    Toggle("", isOn: Binding(get: { model.launchAtLogin }, set: { model.setLaunchAtLogin($0) }))
                        .toggleStyle(.switch)
                        .labelsHidden()
                }
            }

            Card(title: "IN THE SWITCHER") {
                KeyLegend()
            }
        }
    }
}

private struct HotkeyHero: View {
    let symbol: String
    let key: String
    let releaseToConfirm: Bool

    var body: some View {
        VStack(spacing: 16) {
            HStack(spacing: 12) {
                Keycap(label: symbol)
                Text("+").font(.system(size: 18, weight: .medium)).foregroundStyle(.secondary)
                Keycap(label: key, fontSize: 15, minWidth: key == "tab" ? 84 : 150)
            }
            Text(caption)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .animation(.spring(duration: 0.3), value: key)
        .animation(.spring(duration: 0.3), value: symbol)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(LinearGradient(
                    colors: [Color(red: 0.55, green: 0.36, blue: 0.96).opacity(0.10), SettingsPane.ranking.tint.opacity(0.06)],
                    startPoint: .topLeading, endPoint: .bottomTrailing))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06))
        )
    }
}

extension HotkeyHero {
    var caption: String {
        let k = key == "tab" ? "Tab" : "Space"
        if symbol == "⌘" && key == "tab" {
            return releaseToConfirm ? "Tap ⌘Tab to jump to the best guess. Keep holding ⌘ to see the list."
                                    : "Press ⌘Tab, then Return to switch."
        }
        return releaseToConfirm ? "Hold \(symbol), tap \(k), release to switch."
                                : "Press \(symbol)\(k), then Return to switch."
    }
}

private struct KeyLegend: View {
    private let items: [([String], String)] = [
        (["j", "k"], "Move down / up"),
        (["1", "5"], "Run a suggestion"),
        (["l"], "Show and step through the highlighted app's windows"),
        (["⏎"], "Switch to the highlighted app"),
        (["→"], "Into the suggestions (then ↑↓, ← back)"),
        (["esc"], "Close"),
    ]

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                HStack(spacing: 6) {
                    ForEach(item.0, id: \.self) { key in
                        Keycap(label: key, fontSize: 11, height: 22, minWidth: 24)
                        if key != item.0.last { Text(item.0.first == "1" ? "–" : "/").foregroundStyle(.tertiary) }
                    }
                    Text(item.1).font(.system(size: 12)).foregroundStyle(.secondary).padding(.leading, 6)
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                if index < items.count - 1 { Divider().padding(.leading, 14) }
            }
        }
    }
}
