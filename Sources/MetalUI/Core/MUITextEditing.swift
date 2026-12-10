//
//  MUITextEditing.swift
//  MetalUI
//
//  Pure single-line text editing: a buffer with a selection, and the
//  commands hosts translate keyboard input into. Offsets count Characters
//  (grapheme clusters), so a caret can never land inside an emoji or an
//  accented letter. No Metal, no UI — unit-testable.
//

nonisolated public enum MUITextEditCommand: Hashable, Sendable {
    /// Typed or pasted text; replaces the selection.
    case insert(String)
    case deleteBackward
    case deleteForward
    /// Caret movement; `extend` grows the selection instead (Shift).
    case moveLeft(extend: Bool)
    case moveRight(extend: Bool)
    case moveToStart(extend: Bool)
    case moveToEnd(extend: Bool)
    case selectAll
    /// Return / Go.
    case submit
    /// Escape: abandon editing.
    case cancel
}

nonisolated public struct MUITextBuffer: Hashable, Sendable {
    public private(set) var text: String
    /// Where the selection started (stays put while extending).
    public private(set) var anchor: Int
    /// The caret end of the selection.
    public private(set) var caret: Int

    public init(_ text: String = "", caret: Int? = nil) {
        self.text = text
        let end = text.count
        self.caret = min(max(caret ?? end, 0), end)
        self.anchor = self.caret
    }

    public var selection: Range<Int> { min(anchor, caret)..<max(anchor, caret) }
    public var hasSelection: Bool { anchor != caret }
    public var selectedText: String { String(characters(in: selection)) }

    /// Text before the caret / selection bounds — what hosts measure to
    /// place the caret and highlight.
    public func prefix(upTo offset: Int) -> String {
        String(text.prefix(offset))
    }

    public mutating func setText(_ newText: String) {
        text = newText
        caret = newText.count
        anchor = caret
    }

    /// Applies an editing command. `submit` and `cancel` don't change the
    /// buffer (the owner handles them); returns whether the text changed.
    @discardableResult
    public mutating func apply(_ command: MUITextEditCommand) -> Bool {
        let before = text
        switch command {
        case .insert(let string):
            replaceSelection(with: string)
        case .deleteBackward:
            if hasSelection { replaceSelection(with: "") }
            else if caret > 0 { replace(caret - 1..<caret, with: "") }
        case .deleteForward:
            if hasSelection { replaceSelection(with: "") }
            else if caret < text.count { replace(caret..<caret + 1, with: "") }
        case .moveLeft(let extend):
            if !extend && hasSelection { collapse(to: selection.lowerBound) }
            else { moveCaret(to: caret - 1, extend: extend) }
        case .moveRight(let extend):
            if !extend && hasSelection { collapse(to: selection.upperBound) }
            else { moveCaret(to: caret + 1, extend: extend) }
        case .moveToStart(let extend):
            moveCaret(to: 0, extend: extend)
        case .moveToEnd(let extend):
            moveCaret(to: text.count, extend: extend)
        case .selectAll:
            anchor = 0
            caret = text.count
        case .submit, .cancel:
            break
        }
        return text != before
    }

    // MARK: - Private

    private func characters(in range: Range<Int>) -> Substring {
        let lower = text.index(text.startIndex, offsetBy: range.lowerBound)
        let upper = text.index(text.startIndex, offsetBy: range.upperBound)
        return text[lower..<upper]
    }

    private mutating func replaceSelection(with string: String) {
        replace(selection, with: string)
    }

    private mutating func replace(_ range: Range<Int>, with string: String) {
        let lower = text.index(text.startIndex, offsetBy: range.lowerBound)
        let upper = text.index(text.startIndex, offsetBy: range.upperBound)
        // Single-line field: newlines from paste become spaces ("\r\n" is
        // one Character, so it becomes one space).
        let clean = String(string.map { $0.isNewline ? " " : $0 })
        text.replaceSubrange(lower..<upper, with: clean)
        // Clamped: a combining mark merges into the previous Character, so
        // the text can grow by fewer Characters than were inserted.
        caret = min(range.lowerBound + clean.count, text.count)
        anchor = caret
    }

    private mutating func moveCaret(to offset: Int, extend: Bool) {
        caret = min(max(offset, 0), text.count)
        if !extend { anchor = caret }
    }

    private mutating func collapse(to offset: Int) {
        caret = offset
        anchor = offset
    }
}
