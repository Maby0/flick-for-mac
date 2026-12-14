import AppKit
import SwiftUI
import FlickCore

extension SwitcherPanel {
    /// Opens the panel and takes the keyboard immediately. With `revealAfter` > 0 it
    /// stays invisible (and lets clicks through) until then, so a quick tap-and-release
    /// switches without it ever appearing, while letters, j/k and Esc already work.
    func show(rows: [SwitcherRow], footer: String, releaseModifier: NSEvent.ModifierFlags?,
              revealAfter delay: TimeInterval = 0, suggestions: [SuggestionRow] = []) {
        model.rows = Array(rows.prefix(Self.maxRows))
        model.selected = 0
        model.footer = footer
        model.suggestions = suggestions
        model.suggestionSelected = nil

        let height = contentHeight
        let width = totalWidth
        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        if let frame = screen?.visibleFrame {
            setFrame(NSRect(x: frame.midX - width / 2, y: frame.midY - height / 2 + frame.height * 0.1,
                            width: width, height: height), display: false)
        }
        reveal?.cancel()
        if delay > 0 {
            alphaValue = 0
            ignoresMouseEvents = true
            let work = DispatchWorkItem { [weak self] in self?.revealNow() }
            reveal = work
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
        } else {
            alphaValue = 1
            ignoresMouseEvents = false
        }
        makeKeyAndOrderFront(nil)
        if keyMonitor == nil {
            keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, self.isVisible else { return event }
                return self.handleKey(event) ? nil : event
            }
        }

        // Only arm release-to-confirm if the modifier is still down right now;
        // otherwise a very quick tap would leave the panel open for j/k instead.
        if let m = releaseModifier, NSEvent.modifierFlags.contains(m) {
            armedModifier = m
        } else {
            armedModifier = nil
        }
    }

    var totalWidth: CGFloat { Self.width + (model.suggestions.isEmpty ? 0 : Self.suggestionsWidth) }

    var contentHeight: CGFloat {
        let list = CGFloat(model.rows.count) * (model.rows.count >= Self.compactFrom ? Self.compactRowHeight : Self.rowHeight) + 16 + 22
        let pane: CGFloat = model.suggestions.isEmpty ? 0 : 44 + CGFloat(model.suggestions.count) * 62 + 12
        return max(list, pane)
    }

    /// → (or Space without ⌘): highlight the first suggestion, then step to the next
    /// (wraps). Releasing ⌘ or Return then runs it. (Space can't be the key with ⌘ held:
    /// ⌘Space is Spotlight's shortcut and macOS takes it first.)
    func stepSuggestion() {
        guard !model.suggestions.isEmpty else { return }
        model.suggestionSelected = model.suggestionSelected.map { ($0 + 1) % model.suggestions.count } ?? 0
        revealNow()
    }

    /// Grow or shrink downwards from the top edge when rows are added or removed.
    private func relayout() {
        var f = frame
        let h = contentHeight
        f.origin.y += f.height - h
        f.size.height = h
        f.size.width = totalWidth
        setFrame(f, display: true)
    }

    /// True while ⌘ is held and releasing it will confirm.
    var isArmed: Bool { armedModifier != nil }

    var selectedAppID: String? {
        model.rows.indices.contains(model.selected) ? model.rows[model.selected].appID : nil
    }

    /// The rows of an app (its first row and any of its other windows), top to bottom.
    func rowIndices(ofApp id: String) -> [Int] {
        model.rows.indices.filter { model.rows[$0].appID == id }
    }

    func appRowIndex(_ id: String) -> Int? { rowIndices(ofApp: id).first }

    /// Repeated letters: the app's next row (its next window).
    func cycle(appID: String) {
        let rows = rowIndices(ofApp: appID)
        guard let first = rows.first else { return }
        if let at = rows.firstIndex(of: model.selected), at + 1 < rows.count {
            model.selected = rows[at + 1]
        } else {
            model.selected = first
        }
        revealNow()
    }

    /// Whether the panel is on screen and visible (not just holding the keyboard).
    var isRevealed: Bool { isVisible && alphaValue > 0 }

    func revealNow() {
        reveal?.cancel()
        reveal = nil
        guard isVisible, alphaValue < 1 else { return }
        ignoresMouseEvents = false
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.08
            animator().alphaValue = 1
        }
    }
}
