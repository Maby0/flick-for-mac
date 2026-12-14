import AppKit
import SwiftUI
import FlickCore

/// A non-activating floating panel: it takes keyboard focus without activating our
/// app, so the app being switched away from never visibly loses focus, and showing
/// it costs one orderFront of a window that already exists.
final class SwitcherPanel: NSPanel {
    static let maxRows = 16
    static let rowHeight: CGFloat = 44
    /// Rows shrink when there are many, so nothing gets cut off (2026-09-28).
    static let compactRowHeight: CGFloat = 34
    static let compactFrom = 12
    static let width: CGFloat = 380
    static let suggestionsWidth: CGFloat = 300

    let model = SwitcherModel()
    var onConfirm: ((_ bundleID: String, _ rank: Int) -> Void)?
    /// A letter was pressed; returns whether an app answered to it.
    var onLetter: ((String) -> Bool)?
    /// ⇧ + letter: give the highlighted row's app that letter.
    var onAssign: ((_ bundleID: String, _ letter: String) -> Void)?
    /// A suggestion was confirmed (index into model.suggestions).
    var onSuggestion: ((Int) -> Void)?
    /// ⌥ + number, or ⌫ on the highlighted suggestion: clear it.
    var onDismissSuggestion: ((Int) -> Void)?

    /// When set, releasing this modifier confirms the selection (Cmd-Tab style).
    var armedModifier: NSEvent.ModifierFlags?
    /// In-process key monitor while open: sees keys even with ⌘ held (which can turn
    /// them into key equivalents) and isn't affected by other apps' Secure Input.
    var keyMonitor: Any?
    /// Pending fade-in while the panel is open but not yet shown.
    var reveal: DispatchWorkItem?

    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: Self.width, height: 200),
                   styleMask: [.nonactivatingPanel, .borderless],
                   backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .popUpMenu
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        contentView = NSHostingView(rootView: SwitcherView(model: model))
    }

    override var canBecomeKey: Bool { true }

    override func keyDown(with event: NSEvent) {
        if !handleKey(event) { super.keyDown(with: event) }
    }


    override func flagsChanged(with event: NSEvent) {
        if let m = armedModifier, !event.modifierFlags.contains(m) { confirm() }
    }

    override func resignKey() {
        super.resignKey()
        dismiss()
    }
}
