import SwiftUI
import FlickCore

struct SettingsView: View {
    @ObservedObject var model: SettingsModel
    @State var pane: SettingsPane? = .general

    var body: some View {
        NavigationSplitView {
            List(SettingsPane.allCases, selection: $pane) { p in
                Label {
                    Text(p.title).font(.system(size: 13))
                } icon: {
                    IconTile(symbol: p.symbol, tint: p.tint)
                }
                .padding(.vertical, 2)
                .tag(p)
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(200)
            .safeAreaInset(edge: .bottom) { SidebarFooter(model: model) }
        } detail: {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    let current = pane ?? .general
                    PaneHeader(pane: current)
                    switch current {
                    case .general: GeneralPane(model: model)
                    case .appKeys: AppKeysPane(model: model)
                    case .webApps: WebAppsPane(model: model)
                    case .ranking: RankingPane(model: model)
                    case .insights: InsightsPane(model: model)
                    case .permissions: PermissionsPane(model: model)
                    }
                }
                .padding(.horizontal, 32)
                .padding(.top, 28)
                .padding(.bottom, 32)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
            .background(Color(nsColor: .windowBackgroundColor))
        }
        .frame(minWidth: 780, minHeight: 560)
        .onChange(of: pane) { _, _ in model.refresh() }
    }
}

private struct SidebarFooter: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        HStack(spacing: 8) {
            Circle().fill(Color.secondary.opacity(0.5)).frame(width: 7, height: 7)
            Text("Everything stays on this Mac")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Spacer()
            Text("v0.1").font(.system(size: 11)).foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }
}
