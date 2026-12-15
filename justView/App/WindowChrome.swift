import AppKit

/// Closes on Esc (`cancelOperation`) — standard panel behavior.
@MainActor
final class EscClosableWindow: NSWindow {
    var onEscape: (() -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) {
        if let onEscape {
            onEscape()
        } else {
            orderOut(sender)
        }
    }
}

/// Default size for Settings-style utility panels (Info, Settings).
enum UtilityWindowMetrics {
    static let defaultWidth: CGFloat = 440
    static let minWidth: CGFloat = 380
}

enum WindowPlacement {
    /// Center `window` in `screen`'s visible frame (or main screen).
    @MainActor
    static func center(_ window: NSWindow, on screen: NSScreen? = nil) {
        let screen = screen ?? window.screen ?? NSScreen.main
        guard let visible = screen?.visibleFrame else {
            window.center()
            return
        }
        var frame = window.frame
        frame.origin.x = visible.midX - frame.width / 2
        frame.origin.y = visible.midY - frame.height / 2
        window.setFrame(frame, display: true)
    }

    /// Center utility panel over `parent` window, clamped to visible frame.
    @MainActor
    static func center(_ window: NSWindow, over parent: NSWindow) {
        let screen = parent.screen ?? window.screen ?? NSScreen.main
        guard let visible = screen?.visibleFrame else {
            window.center()
            return
        }
        var frame = window.frame
        let parentFrame = parent.frame
        frame.origin.x = parentFrame.midX - frame.width / 2
        frame.origin.y = parentFrame.midY - frame.height / 2
        frame = clamp(frame: frame, to: visible)
        window.setFrame(frame, display: true)
    }

    @MainActor
    private static func clamp(frame: NSRect, to visible: NSRect) -> NSRect {
        var f = frame
        if f.maxX > visible.maxX { f.origin.x = visible.maxX - f.width }
        if f.minX < visible.minX { f.origin.x = visible.minX }
        if f.maxY > visible.maxY { f.origin.y = visible.maxY - f.height }
        if f.minY < visible.minY { f.origin.y = visible.minY }
        return f
    }
}

enum ViewerKeyboardShortcuts {
    private static func plainLetterKey(_ event: NSEvent) -> Bool {
        event.modifierFlags.intersection([.command, .control, .option]).isEmpty
    }

    /// Plain `i` (US) or same physical key / `ш` (Russian), no modifiers.
    static func shouldToggleInfo(_ event: NSEvent) -> Bool {
        guard plainLetterKey(event) else { return false }
        if event.keyCode == 34 { return true }
        let char = event.charactersIgnoringModifiers?.lowercased() ?? ""
        return char == "i" || char == "ш"
    }

    /// Plain `f` (US) or physical F key / `а` (Russian), no modifiers.
    static func shouldToggleFullScreen(_ event: NSEvent) -> Bool {
        guard plainLetterKey(event) else { return false }
        if event.keyCode == 3 { return true }
        let char = event.charactersIgnoringModifiers?.lowercased() ?? ""
        return char == "f" || char == "а"
    }

    /// Plain Backspace/Delete (no ⌘/⌃/⌥/⇧) — move the current file to Trash.
    static func shouldMoveCurrentToTrash(_ event: NSEvent) -> Bool {
        guard plainLetterKey(event), !event.modifierFlags.contains(.shift) else { return false }
        return event.keyCode == 51
    }

    /// Plain Esc (no ⌘/⌃/⌥/⇧).
    static func isEscapeKey(_ event: NSEvent) -> Bool {
        guard plainLetterKey(event), !event.modifierFlags.contains(.shift) else { return false }
        return event.keyCode == 53
    }

    enum EscapeAction: Equatable {
        case closeInfo
        case closeWindow
        case passThrough
    }

    /// Esc closes Info first; otherwise it closes the main window like ⌘Q, unless a sheet is attached.
    static func escapeAction(infoVisible: Bool, sheetAttached: Bool) -> EscapeAction {
        if infoVisible { return .closeInfo }
        if sheetAttached { return .passThrough }
        return .closeWindow
    }
}