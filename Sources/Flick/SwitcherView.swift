import AppKit
import SwiftUI
import FlickCore

struct SwitcherView: View {
    @ObservedObject var model: SwitcherModel

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            list.frame(width: SwitcherPanel.width)
            if !model.suggestions.isEmpty {
                Divider().opacity(0.4)
                SuggestionsPane(model: model).frame(width: SwitcherPanel.suggestionsWidth)
            }
        }
        .background(VisualEffect())
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var list: some View {
        VStack(spacing: 0) {
            VStack(spacing: 0) {
                let compact = model.rows.count >= SwitcherPanel.compactFrom
                ForEach(Array(model.rows.enumerated()), id: \.element.id) { index, row in
                    RowView(row: row, isSelected: model.suggestionSelected == nil && index == model.selected, compact: compact)
                }
            }
            .padding(.horizontal, 8)
            .padding(.top, 8)

            Text(model.footer)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, minHeight: 22)
                .padding(.bottom, 8)
        }
    }
}

private struct RowView: View {
    let row: SwitcherRow
    let isSelected: Bool
    var compact = false

    var body: some View {
        HStack(spacing: 10) {
            Image(nsImage: row.icon)
                .resizable()
                .frame(width: compact ? 22 : 28, height: compact ? 22 : 28)
            VStack(alignment: .leading, spacing: compact ? 0 : 1) {
                Text(row.name)
                    .font(.system(size: compact ? 12.5 : (row.detail == nil ? 14 : 13), weight: .medium))
                    .lineLimit(1)
                if let detail = row.detail {
                    Text(detail)
                        .font(.system(size: compact ? 10 : 11))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .foregroundStyle(isSelected ? AnyShapeStyle(.white.opacity(0.85)) : AnyShapeStyle(.secondary))
                }
            }
            Spacer(minLength: 6)
            if row.isFullScreen {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(isSelected ? AnyShapeStyle(.white.opacity(0.85)) : AnyShapeStyle(.tertiary))
                    .help("Full screen")
            }
            if let badge = row.badge {
                Text(badge)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(Capsule().fill(Color.red))
            }
            if let key = row.key {
                Text(key.uppercased())
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .frame(width: 18, height: 18)
                    .background(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(isSelected ? Color.white.opacity(0.22) : Color.primary.opacity(0.08))
                    )
                    .foregroundStyle(isSelected ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary))
            } else {
                Color.clear.frame(width: 18, height: 18) // no letter (digits are for suggestions)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: compact ? SwitcherPanel.compactRowHeight : SwitcherPanel.rowHeight)
        .foregroundStyle(isSelected ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isSelected ? Color.accentColor : Color.clear)
        )
    }
}

private struct SuggestionsPane: View {
    @ObservedObject var model: SwitcherModel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "sparkles").font(.system(size: 11, weight: .semibold)).foregroundStyle(.purple)
                Text("Suggested").font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
                Spacer()
                Text("⌥ clears").font(.system(size: 10, weight: .medium)).foregroundStyle(.tertiary)
                Text("1–\(model.suggestions.count)").font(.system(size: 10, weight: .bold, design: .rounded))
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(RoundedRectangle(cornerRadius: 4).fill(Color.primary.opacity(0.08)))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 6)
            .frame(height: 32)
            ForEach(Array(model.suggestions.enumerated()), id: \.element.id) { i, s in
                let selected = model.suggestionSelected == i
                HStack(spacing: 10) {
                    Text("\(i + 1)")
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .frame(width: 18, height: 18)
                        .background(RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(selected ? Color.white.opacity(0.25) : Color.primary.opacity(0.08)))
                        .foregroundStyle(selected ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary))
                    Image(nsImage: s.icon).resizable().frame(width: 28, height: 28)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(s.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                        Text(s.detail).font(.system(size: 11)).lineLimit(1)
                            .foregroundStyle(selected ? AnyShapeStyle(.white.opacity(0.85)) : AnyShapeStyle(.secondary))
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 10)
                .frame(height: 56)
                .foregroundStyle(selected ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(selected ? AnyShapeStyle(Color.purple.gradient) : AnyShapeStyle(Color.primary.opacity(0.05)))
                )
            }
        }
        .padding(8)
    }
}

private struct VisualEffect: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .hudWindow
        v.blendingMode = .behindWindow
        v.state = .active
        return v
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}
