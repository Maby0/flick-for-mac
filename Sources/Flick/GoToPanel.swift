import AppKit
import SwiftUI

struct GoToRow: Identifiable, Equatable {
    let id: String
    let title: String
    let subtitle: String
    let icon: NSImage

    static func == (a: GoToRow, b: GoToRow) -> Bool { a.id == b.id && a.title == b.title }
}

final class GoToModel: ObservableObject {
    @Published var query = ""
    @Published var rows: [GoToRow] = []
    @Published var selected = 0
    @Published var status: String?
    /// Bumped on every show, to re-focus the text field.
    @Published var focusToken = 0
}

/// Spotlight-style "Go to…" box: a non-activating panel (the app you're in keeps its
/// place) that takes the keyboard for typing.
final class GoToPanel: NSPanel {
    static let width: CGFloat = 580
    let model = GoToModel()
    var onQuery: ((String) -> Void)?
    var onSubmit: ((Int) -> Void)?

    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: Self.width, height: 64),
                   styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .popUpMenu
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        contentView = NSHostingView(rootView: GoToView(
            model: model,
            onChange: { [weak self] q in self?.onQuery?(q) },
            onSubmit: { [weak self] in self?.submit() },
            onMove: { [weak self] d in self?.move(d) },
            onEscape: { [weak self] in self?.dismiss() }))
    }

    override var canBecomeKey: Bool { true }

    func show() {
        model.query = ""
        model.rows = []
        model.selected = 0
        model.status = nil
        model.focusToken += 1
        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        if let f = screen?.visibleFrame {
            setFrameTopLeftPoint(NSPoint(x: f.midX - Self.width / 2, y: f.maxY - f.height * 0.22))
        }
        relayout()
        makeKeyAndOrderFront(nil)
    }

    func setRows(_ rows: [GoToRow], keepSelection: Bool = false) {
        let selectedID = model.rows.indices.contains(model.selected) ? model.rows[model.selected].id : nil
        model.rows = rows
        if keepSelection, let selectedID, let i = rows.firstIndex(where: { $0.id == selectedID }) {
            model.selected = i
        } else {
            model.selected = 0
        }
        relayout()
    }

    private func relayout() {
        let height: CGFloat = 60 + (model.rows.isEmpty ? 0 : CGFloat(model.rows.count) * 46 + 12)
            + (model.status == nil ? 0 : 24)
        var f = frame
        f.origin.y += f.height - height
        f.size = NSSize(width: Self.width, height: height)
        setFrame(f, display: true)
    }

    private func move(_ delta: Int) {
        guard !model.rows.isEmpty else { return }
        model.selected = (model.selected + delta + model.rows.count) % model.rows.count
    }

    private func submit() {
        guard model.rows.indices.contains(model.selected) else { return }
        let i = model.selected
        dismiss()
        onSubmit?(i)
    }

    func dismiss() { orderOut(nil) }

    override func resignKey() {
        super.resignKey()
        dismiss()
    }
}

private struct GoToView: View {
    @ObservedObject var model: GoToModel
    let onChange: (String) -> Void
    let onSubmit: () -> Void
    let onMove: (Int) -> Void
    let onEscape: () -> Void
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "arrow.turn.down.right")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.secondary)
                TextField("Go to…  (a chat, an app, a site)", text: $model.query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 22, weight: .regular))
                    .focused($focused)
                    .onSubmit(onSubmit)
                    .onKeyPress(.upArrow) { onMove(-1); return .handled }
                    .onKeyPress(.downArrow) { onMove(1); return .handled }
                    .onKeyPress(.tab) { onMove(1); return .handled }
                    .onKeyPress(.escape) { onEscape(); return .handled }
            }
            .padding(.horizontal, 18)
            .frame(height: 60)

            if !model.rows.isEmpty {
                Divider().opacity(0.5)
                VStack(spacing: 2) {
                    ForEach(Array(model.rows.enumerated()), id: \.element.id) { i, row in
                        GoToRowView(row: row, selected: i == model.selected)
                    }
                }
                .padding(6)
            }
            if let status = model.status {
                Text(status)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 18)
                    .frame(height: 24)
            }
        }
        .background(GoToEffect())
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .onChange(of: model.query) { _, q in onChange(q) }
        .onChange(of: model.focusToken) { _, _ in focused = true }
        .onAppear { focused = true }
    }
}

private struct GoToRowView: View {
    let row: GoToRow
    let selected: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(nsImage: row.icon).resizable().frame(width: 26, height: 26)
            VStack(alignment: .leading, spacing: 1) {
                Text(row.title).font(.system(size: 14, weight: .medium)).lineLimit(1)
                Text(row.subtitle).font(.system(size: 11)).lineLimit(1)
                    .foregroundStyle(selected ? AnyShapeStyle(.white.opacity(0.8)) : AnyShapeStyle(.secondary))
            }
            Spacer()
            if selected {
                Image(systemName: "return").font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.8))
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 44)
        .foregroundStyle(selected ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(selected ? Color.accentColor : .clear))
    }
}

private struct GoToEffect: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .hudWindow
        v.blendingMode = .behindWindow
        v.state = .active
        return v
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}
