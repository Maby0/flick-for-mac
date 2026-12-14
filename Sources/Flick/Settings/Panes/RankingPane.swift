import SwiftUI
import FlickCore

// MARK: - Ranking

struct RankingPane: View {
    @ObservedObject var model: SettingsModel

    private let habitColor = Color(red: 0.16, green: 0.49, blue: 0.98)
    private let recencyColor = Color(red: 0.36, green: 0.78, blue: 0.95)
    private let frequencyColor = Color(red: 0.55, green: 0.36, blue: 0.96)

    var body: some View {
        let w = model.config.weights
        let total = max(w.habit + w.recency + w.frequency, 0.0001)
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Once Flick knows you").font(.system(size: 13, weight: .semibold))
                GeometryReader { geo in
                    HStack(spacing: 3) {
                        segment(w.habit / total, habitColor, geo.size.width)
                        segment(w.recency / total, recencyColor, geo.size.width)
                        segment(w.frequency / total, frequencyColor, geo.size.width)
                    }
                }
                .frame(height: 14)
                HStack(spacing: 16) {
                    legend("Habits", w.habit / total, habitColor)
                    legend("Recency", w.recency / total, recencyColor)
                    legend("Frequency", w.frequency / total, frequencyColor)
                }
                Text("With no history yet, habits hand their share to recency, so a new install behaves exactly like Cmd-Tab.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(nsColor: .controlBackgroundColor)))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.primary.opacity(0.07)))

            Card(title: "SIGNALS") {
                Row(title: "Habits", subtitle: "Where you usually go from the current app.") {
                    PercentSlider(value: $model.config.weights.habit, tint: habitColor)
                }
                Row(title: "Recency", subtitle: "Most recently used first, like Cmd-Tab.") {
                    PercentSlider(value: $model.config.weights.recency, tint: recencyColor)
                }
                Row(title: "Frequency", subtitle: "Apps you use most overall.", divider: false) {
                    PercentSlider(value: $model.config.weights.frequency, tint: frequencyColor)
                }
            }

            Card(title: "NOTIFICATIONS") {
                Row(title: "Fresh badge boost", subtitle: "Lift for an app whose Dock badge just appeared or went up.") {
                    PercentSlider(value: $model.config.weights.newBadgeBoost, tint: .red)
                }
                Row(title: "Counts as fresh for", divider: false) {
                    Stepper(value: $model.config.weights.newBadgeWindow, in: 30...600, step: 30) {
                        Text("\(Int(model.config.weights.newBadgeWindow)) s")
                            .font(.system(size: 12, design: .monospaced))
                            .frame(width: 48, alignment: .trailing)
                    }
                }
            }

            HStack {
                Spacer()
                Button("Reset to defaults") { model.resetWeights() }
            }
        }
    }

    private func segment(_ share: Double, _ color: Color, _ width: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 4, style: .continuous)
            .fill(color.gradient)
            .frame(width: max(4, (width - 6) * share))
    }

    private func legend(_ name: String, _ share: Double, _ color: Color) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(name).font(.system(size: 12))
            Text("\(Int((share * 100).rounded()))%").font(.system(size: 12, design: .monospaced)).foregroundStyle(.secondary)
        }
    }
}

struct PercentSlider: View {
    @Binding var value: Double
    let tint: Color

    var body: some View {
        HStack(spacing: 10) {
            Slider(value: $value, in: 0...1).tint(tint).frame(width: 160)
            Text("\(Int((value * 100).rounded()))%")
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(.secondary)
                .frame(width: 38, alignment: .trailing)
        }
    }
}
