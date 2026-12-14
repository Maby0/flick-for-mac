import AppKit
import SwiftUI
import FlickCore

extension SwitcherPanel {
    /// Moving means the user is choosing, so show the list straight away.
    func move(_ delta: Int) {
        guard !model.rows.isEmpty else { return }
        model.suggestionSelected = nil
        model.selected = (model.selected + delta + model.rows.count) % model.rows.count
        revealNow()
    }

    /// Refresh the letters shown on rows after one is assigned.
    func setKeys(_ keys: [String: String]) {
        model.rows = model.rows.map { var r = $0; if !r.id.hasPrefix("wnd:") { r.key = keys[r.id] }; return r }
    }

    func select(_ index: Int) {
        guard !model.rows.isEmpty else { return }
        model.selected = (index % model.rows.count + model.rows.count) % model.rows.count
    }

    func confirmSelection(index: Int? = nil) {
        confirm(index: index)
    }

    func dismiss() {
        reveal?.cancel()
        reveal = nil
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        armedModifier = nil
        orderOut(nil)
        alphaValue = 1
        ignoresMouseEvents = false
    }

    func confirm(index: Int? = nil) {
        if index == nil, let s = model.suggestionSelected, model.suggestions.indices.contains(s) {
            dismiss()
            onSuggestion?(s)
            return
        }
        let i = index ?? model.selected
        guard model.rows.indices.contains(i) else { return dismiss() }
        let row = model.rows[i]
        dismiss()
        onConfirm?(row.id, i)
    }

    /// Clears suggestion `n` here and in the engine; the rest move up, the panel stays open.
    func dismissSuggestion(_ n: Int) {
        guard model.suggestions.indices.contains(n) else { return }
        model.suggestions.remove(at: n)
        if let s = model.suggestionSelected {
            model.suggestionSelected = model.suggestions.isEmpty ? nil : min(s, model.suggestions.count - 1)
        }
        onDismissSuggestion?(n)
    }
}
