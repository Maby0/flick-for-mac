import AppKit
import SwiftUI
import FlickCore

extension SwitcherPanel {
    private static let digitKeyCodes: [UInt16: Int] = [18: 0, 19: 1, 20: 2, 21: 3, 23: 4, 22: 5, 26: 6, 28: 7, 25: 8]

    /// Key codes, not characters: with Option held, "j" types "∆".
    func handleKey(_ event: NSEvent) -> Bool {
        // In the suggestions pane: up/down (and j/k) move between suggestions, ← goes back.
        if let current = model.suggestionSelected, !model.suggestions.isEmpty {
            let n = model.suggestions.count
            switch event.keyCode {
            case 38, 125, 124: model.suggestionSelected = (current + 1) % n; return true   // j, ↓, →
            case 40, 126: model.suggestionSelected = (current - 1 + n) % n; return true    // k, ↑
            case 123: model.suggestionSelected = nil; return true                           // ← back to the list
            case 51, 117: dismissSuggestion(current); return true                           // ⌫, ⌦: clear it
            default: break
            }
        }
        switch event.keyCode {
        case 38, 125, 48: move(event.modifierFlags.contains(.shift) ? -1 : 1) // j, down, tab
        case 40, 126: move(-1)                                                  // k, up
        case 36, 76: confirm()                                                  // return, enter
        // Space: only reachable when ⌘ isn't held (⌘Space is Spotlight's).
        case 49: model.suggestions.isEmpty ? confirm() : stepSuggestion()
        case 53: dismiss()                                                      // escape
        case 124: stepSuggestion()                                              // →: into suggestions
        default:
            if let n = Self.digitKeyCodes[event.keyCode], event.modifierFlags.contains(.option) {
                // ⌥ + number clears that suggestion (not ⇧: ⌘⇧3/4/5 are macOS screenshots).
                dismissSuggestion(n)
            } else if let n = Self.digitKeyCodes[event.keyCode] {
                // Digits run suggestions: ⌘Tab, 1 = the top one. Apps are on letters.
                if model.suggestions.indices.contains(n) {
                    dismiss()
                    onSuggestion?(n)
                }
            } else if let letter = event.charactersIgnoringModifiers.flatMap(AppKeys.normalise) {
                if event.modifierFlags.contains(.shift), model.rows.indices.contains(model.selected) {
                    onAssign?(model.rows[model.selected].appID, letter)
                } else {
                    _ = onLetter?(letter)
                }
            }
            // Swallow everything else while open: with ⌘ held, stray keys would
            // otherwise become key equivalents.
        }
        return true
    }
}
