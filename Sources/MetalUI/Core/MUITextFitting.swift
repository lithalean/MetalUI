//
//  MUITextFitting.swift
//  MetalUI
//
//  Text fitting on top of MUIContext's measurement: truncation with an
//  ellipsis and greedy word wrapping. Single-line glyph runs stay the
//  renderer primitive; these helpers decide *which* strings to draw.
//

/// Vertical font metrics in layout units.
nonisolated public struct MUIFontMetrics: Hashable, Sendable {
    public var ascent: Float
    public var descent: Float
    public var lineHeight: Float

    public init(ascent: Float, descent: Float, lineHeight: Float) {
        self.ascent = ascent
        self.descent = descent
        self.lineHeight = lineHeight
    }
}

nonisolated public enum MUITruncation: Hashable, Sendable {
    /// "A long title…"
    case tail
    /// "/Volumes/Mov…/poster.jpg" — keeps both ends (paths, file names).
    case middle
}

extension MUIContext {

    /// `text` shortened with "…" so it measures at most `maxWidth`.
    public func truncate(_ text: String, font: MUIFont, maxWidth: Float,
                         mode: MUITruncation = .tail) -> String {
        guard measureText(text, font) > maxWidth else { return text }
        let ellipsis = "…"
        guard measureText(ellipsis, font) <= maxWidth else { return "" }
        let characters = Array(text)

        // Largest kept-character count that still fits, by binary search.
        var low = 0, high = characters.count
        var best = ellipsis
        while low <= high {
            let kept = (low + high) / 2
            let candidate: String
            switch mode {
            case .tail:
                candidate = String(characters.prefix(kept)).trimmingTrailingSpaces() + ellipsis
            case .middle:
                let head = (kept + 1) / 2
                let tail = kept / 2
                candidate = String(characters.prefix(head)) + ellipsis + String(characters.suffix(tail))
            }
            if measureText(candidate, font) <= maxWidth {
                best = candidate
                low = kept + 1
            } else {
                high = kept - 1
            }
        }
        return best
    }

    /// Greedy word wrap into lines no wider than `maxWidth`. Words longer
    /// than a line are broken by character. Explicit newlines are kept.
    public func wrap(_ text: String, font: MUIFont, maxWidth: Float) -> [String] {
        var lines: [String] = []
        for paragraph in text.split(separator: "\n", omittingEmptySubsequences: false) {
            var line = ""
            for word in paragraph.split(separator: " ") {
                let candidate = line.isEmpty ? String(word) : line + " " + word
                if measureText(candidate, font) <= maxWidth {
                    line = candidate
                    continue
                }
                if !line.isEmpty { lines.append(line) }
                // Break an over-long word across lines.
                var piece = ""
                for character in word {
                    if measureText(piece + String(character), font) > maxWidth, !piece.isEmpty {
                        lines.append(piece)
                        piece = ""
                    }
                    piece.append(character)
                }
                line = piece
            }
            lines.append(line)
        }
        return lines
    }
}

private extension String {
    nonisolated func trimmingTrailingSpaces() -> String {
        var result = self
        while result.last == " " { result.removeLast() }
        return result
    }
}
