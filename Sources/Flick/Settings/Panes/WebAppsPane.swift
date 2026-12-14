import SwiftUI
import FlickCore

// MARK: - Web apps

struct WebAppsPane: View {
    @ObservedObject var model: SettingsModel
    @State private var name = ""
    @State private var host = ""
    @State private var color = Color(red: 0.36, green: 0.42, blue: 0.51)
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            Card {
                Row(title: "Watch Chrome tabs",
                    subtitle: "Only these sites' tabs are read, every few seconds, on this Mac.",
                    divider: false) {
                    Toggle("", isOn: $model.config.browserTabs).toggleStyle(.switch).labelsHidden()
                }
            }

            Card(title: "SITES") {
                if model.config.webApps.isEmpty {
                    Text("No sites yet. Add one below.")
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity).padding(18)
                }
                ForEach(Array(model.config.webApps.enumerated()), id: \.element.id) { index, site in
                    VStack(spacing: 0) {
                        HStack(spacing: 10) {
                            Image(nsImage: WebIcon.image(site.rule)).resizable().frame(width: 24, height: 24)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(site.name).font(.system(size: 13)).lineLimit(1)
                                Text(site.host + (site.path ?? "")).font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(.secondary).lineLimit(1)
                            }
                            .layoutPriority(1)
                            Spacer()
                            let profiles = model.chromeProfiles
                            if profiles.count > 1 {
                                Picker("", selection: Binding(get: { site.profile ?? "" },
                                                              set: { model.setProfile($0.isEmpty ? nil : $0, for: site.id) })) {
                                    Text("Any profile").tag("")
                                    Divider()
                                    ForEach(profiles, id: \.dir) { p in Text(p.displayName).tag(p.dir) }
                                }
                                .labelsHidden()
                                .frame(width: 170)
                                .help("Open and jump to this site only in this Chrome profile")
                            }
                            Toggle("Always show", isOn: Binding(get: { site.alwaysShow },
                                                                set: { model.setAlwaysShow($0, for: site.id) }))
                                .toggleStyle(.checkbox)
                                .font(.system(size: 11))
                                .fixedSize()
                                .help("Offer the tab whenever it's open, not only when something new is unread")
                            Button {
                                model.removeSite(site.id)
                            } label: {
                                Image(systemName: "minus.circle.fill").foregroundStyle(.secondary)
                            }
                            .buttonStyle(.borderless)
                            .help("Remove \(site.name)")
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .disabled(!model.config.browserTabs)
                        .opacity(model.config.browserTabs ? 1 : 0.5)
                        if index < model.config.webApps.count - 1 { Divider().padding(.leading, 48) }
                    }
                }
            }

            Card(title: "ADD A SITE") {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 8) {
                        Image(nsImage: WebIcon.image(previewRule)).resizable().frame(width: 24, height: 24)
                        TextField("Name", text: $name)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 130)
                        TextField("youtube.com  or  linkedin.com/feed", text: $host)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12, design: .monospaced))
                            .onSubmit(add)
                        ColorPicker("", selection: $color, supportsOpacity: false).labelsHidden()
                        Button("Add", action: add)
                            .keyboardShortcut(.defaultAction)
                            .disabled(WebAppSite.normaliseHost(host) == nil)
                    }
                    if let error {
                        Label(error, systemImage: "exclamationmark.circle.fill")
                            .font(.system(size: 11)).foregroundStyle(.orange)
                    }
                    if !model.availablePresets.isEmpty {
                        Text("Popular").font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                        FlowChips(sites: model.availablePresets) { model.addPreset($0) }
                    }
                }
                .padding(14)
            }

            Label("Works for any site that shows an unread count in its tab title, like “(3) YouTube”. Add a page (linkedin.com/feed) to always land there. Give a site an App key to reach its tab any time.",
                  systemImage: "info.circle")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)
        }
    }

    private var previewRule: WebAppRule {
        let n = name.trimmingCharacters(in: .whitespaces)
        let label = n.isEmpty ? (WebAppSite.normaliseHost(host) ?? "?") : n
        return WebAppRule(id: "preview", name: label, hosts: [], glyph: String(label.prefix(1)).uppercased(),
                          rgb: WebAppSite.rgb(SettingsModel.hex(NSColor(color))))
    }

    private func add() {
        error = model.addSite(name: name, host: host, color: NSColor(color))
        if error == nil { name = ""; host = "" }
    }
}

/// Wrapping row of one-click preset chips.
private struct FlowChips: View {
    let sites: [WebAppSite]
    let add: (WebAppSite) -> Void

    var body: some View {
        FlowLayout(spacing: 6) {
            ForEach(sites) { site in
                Button { add(site) } label: {
                    HStack(spacing: 5) {
                        Image(nsImage: WebIcon.image(site.rule)).resizable().frame(width: 14, height: 14)
                        Text(site.name).font(.system(size: 11, weight: .medium))
                        Image(systemName: "plus").font(.system(size: 9, weight: .bold)).foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(Color.primary.opacity(0.06)))
                    .overlay(Capsule().strokeBorder(Color.primary.opacity(0.08)))
                }
                .buttonStyle(.plain)
            }
        }
    }
}

private struct FlowLayout: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 400
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x + s.width > width, x > 0 { x = 0; y += rowH + spacing; rowH = 0 }
            x += s.width + spacing
            rowH = max(rowH, s.height)
        }
        return CGSize(width: width, height: y + rowH)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowH: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x + s.width > bounds.maxX, x > bounds.minX { x = bounds.minX; y += rowH + spacing; rowH = 0 }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing
            rowH = max(rowH, s.height)
        }
    }
}
