import SwiftUI
import FlickCore

// MARK: - Insights

struct InsightsPane: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(spacing: 12) {
                StatCard(title: "Top guess right",
                         value: model.stats.scored == 0 ? "–" : percent(model.stats.predictedAccuracy),
                         detail: model.stats.scored == 0 ? "no switches yet" : "over \(model.stats.scored) switches",
                         badge: model.stats.scored == 0 ? nil : deltaBadge)
                StatCard(title: "Panel picks",
                         value: model.stats.switcherPicks == 0 ? "–" : "\(model.stats.switcherTopPicks)/\(model.stats.switcherPicks)",
                         detail: "top suggestion chosen",
                         badge: model.stats.switcherTopPicks == 0 ? nil
                             : StatusPill(text: "\(model.stats.undoneTopPicks) undone in 2 s",
                                          color: model.stats.undoneTopPicks * 5 > model.stats.switcherTopPicks ? .orange : .secondary))
                StatCard(title: "Switches learned",
                         value: (model.liveCount + model.importedCount).formatted(),
                         detail: model.importedCount > 0 ? "\(model.importedCount.formatted()) imported" : "watched live",
                         badge: nil)
            }

            Card(title: "YOUR MOST COMMON SWITCHES") {
                if model.transitions.isEmpty {
                    Text("Nothing yet. Use your Mac for a while, or import your app history below.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(20)
                } else {
                    let top = model.transitions.first?.count ?? 1
                    ForEach(Array(model.transitions.enumerated()), id: \.element.id) { index, t in
                        TransitionRow(t: t, share: Double(t.count) / Double(top),
                                      divider: index < model.transitions.count - 1)
                    }
                }
            }

            Card(title: "HISTORY") {
                Row(title: "Import app history",
                    subtitle: model.importStatus ?? "Learn from macOS's own record of which apps you used. Stays on this Mac.") {
                    if model.importStatus?.hasSuffix("…") == true {
                        ProgressView().controlSize(.small)
                    } else {
                        Button("Import…") { model.importHistory() }
                    }
                }
                Row(title: "Event log", subtitle: "Every switch, with what Flick predicted.", divider: false) {
                    Button("Show in Finder") { model.openEventLog() }
                }
            }
        }
    }

    private var deltaBadge: StatusPill {
        let pts = Int((model.accuracyDelta * 100).rounded())
        return StatusPill(text: "\(pts >= 0 ? "+" : "")\(pts) vs Cmd-Tab", color: pts >= 0 ? .green : .orange)
    }

    private func percent(_ v: Double) -> String { "\(Int((v * 100).rounded()))%" }
}

private struct StatCard: View {
    let title: String
    let value: String
    let detail: String
    let badge: StatusPill?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
            Text(value).font(.system(size: 28, weight: .bold, design: .rounded)).monospacedDigit()
            Text(detail).font(.system(size: 11)).foregroundStyle(.secondary)
            if let badge { badge } else { StatusPill(text: " ", color: .clear).hidden() }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.primary.opacity(0.07)))
    }
}

private struct TransitionRow: View {
    let t: SettingsModel.Transition
    let share: Double
    let divider: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(nsImage: AppInfo.icon(t.from)).resizable().frame(width: 22, height: 22)
                Image(systemName: "arrow.right").font(.system(size: 10, weight: .bold)).foregroundStyle(.tertiary)
                Image(nsImage: AppInfo.icon(t.to)).resizable().frame(width: 22, height: 22)
                Text("\(AppInfo.name(t.from)) → \(AppInfo.name(t.to))")
                    .font(.system(size: 12))
                    .lineLimit(1)
                Spacer()
                Capsule()
                    .fill(SettingsPane.insights.tint.gradient)
                    .frame(width: max(6, 90 * share), height: 6)
                Text("\(t.count)")
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .frame(width: 44, alignment: .trailing)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            if divider { Divider().padding(.leading, 14) }
        }
    }
}
