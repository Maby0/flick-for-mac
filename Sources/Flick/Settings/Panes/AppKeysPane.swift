import SwiftUI
import FlickCore

// MARK: - App keys

struct AppKeysPane: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(spacing: 10) {
                Keycap(label: "⌘", fontSize: 13, height: 30, minWidth: 30)
                Keycap(label: "tab", fontSize: 11, height: 30, minWidth: 44)
                Text("then").font(.system(size: 12)).foregroundStyle(.secondary)
                Keycap(label: exampleLetter, fontSize: 13, height: 30, minWidth: 30)
                Image(systemName: "arrow.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(.tertiary)
                Text(exampleName).font(.system(size: 13, weight: .medium))
                Spacer()
            }
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(SettingsPane.appKeys.tint.opacity(0.09)))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.primary.opacity(0.06)))

            Card(title: "APPS") {
                ForEach(Array(model.keyApps.enumerated()), id: \.element.id) { index, app in
                    VStack(spacing: 0) {
                        HStack(spacing: 10) {
                            Image(nsImage: AppInfo.icon(app.id)).resizable().frame(width: 22, height: 22)
                            Text(app.name).font(.system(size: 13)).lineLimit(1)
                            Spacer()
                            if model.config.appKeys[app.id] != nil {
                                Button { model.useDefaultKey(for: app.id) } label: {
                                    Image(systemName: "arrow.uturn.backward").font(.system(size: 10))
                                }
                                .buttonStyle(.borderless)
                                .foregroundStyle(.secondary)
                                .help("Use the default letter")
                            }
                            TextField(model.defaultKey(for: app.id)?.uppercased() ?? "–", text: Binding(
                                get: { model.config.appKeys[app.id]?.uppercased() ?? "" },
                                set: { model.setKey($0, for: app.id) }))
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 13, weight: .semibold, design: .rounded))
                                .multilineTextAlignment(.center)
                                .frame(width: 36)
                                .help(model.defaultKey(for: app.id).map { "Default: \($0.uppercased()). Type a letter to change it." } ?? "")
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        if index < model.keyApps.count - 1 { Divider().padding(.leading, 46) }
                    }
                }
            }

            HStack {
                Label("Every app gets its first letter by default (grey); the one you use more wins a shared letter. Type to change, clear for none. j, k and l are for moving. In the switcher, ⇧ + a letter sets one too.",
                      systemImage: "info.circle")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 16)
                Button("Reset all to defaults") { model.clearKeys() }
                    .disabled(model.config.appKeys.isEmpty)
            }
        }
    }

    /// An assigned letter if there is one, else what "Suggest" would give the top app.
    private var example: (String, String)? {
        if let first = model.config.appKeys.sorted(by: { $0.value < $1.value }).first {
            return (first.value.uppercased(), AppInfo.name(first.key))
        }
        guard let top = model.keyApps.first,
              let letter = AppKeys.suggest(for: [(bundleID: top.id, name: top.name)], existing: [:])[top.id]
        else { return nil }
        return (letter.uppercased(), top.name)
    }
    private var exampleLetter: String { example?.0 ?? "S" }
    private var exampleName: String { example?.1 ?? "Slack" }
}
