//
//  MUITextLayout.swift
//  MetalUI
//
//  Width-aware text helpers on top of MUIContext.measureText (atlas-backed
//  in the renderer): single-line truncation with an ellipsis, greedy word
//  wrapping, and MUIMultilineText — a wrapped paragraph widget (plots,
//  descriptions). Left-to-right, whitespace-delimited; complex shaping is
//  out of scope (design doc §7).
//

public enum MUITextLayout {

    /// `text` if it fits in `maxWidth`, otherwise the longest prefix that
    /// fits with a trailing "…".
    public static func truncate(_ text: String, font: MUIFont, maxWidth: Float,
                                context: MUIContext) -> String {
        guard maxWidth > 0 else { return "" }
        if context.measureText(text, font) <= maxWidth { return text }

        let ellipsis = "…"
        let available = maxWidth - context.measureText(ellipsis, font)
        guard available > 0 else { return "" }

        // Binary search the longest fitting prefix (by Character)
        let chars = Array(text)
        var low = 0, high = chars.count
        while low < high {
            let mid = (low + high + 1) / 2
            if context.measureText(String(chars[0..<mid]), font) <= available {
                low = mid
            } else {
                high = mid - 1
            }
        }
        let prefix = String(chars[0..<low]).trimmingTrailingSpaces()
        return prefix.isEmpty ? ellipsis : prefix + ellipsis
    }

    /// Greedy word wrap into lines no wider than `maxWidth`. With
    /// `maxLines`, the last line is truncated with an ellipsis when text
    /// remains.
    public static func wrap(_ text: String, font: MUIFont, maxWidth: Float,
                            maxLines: Int? = nil, context: MUIContext) -> [String] {
        let words = text.split(whereSeparator: { $0 == " " || $0 == "\n" || $0 == "\t" })
            .map(String.init)
        guard !words.isEmpty, maxWidth > 0, (maxLines ?? 1) > 0 else { return [] }

        var lines: [String] = []
        var current = ""
        var index = 0
        while index < words.count {
            let candidate = current.isEmpty ? words[index] : current + " " + words[index]
            if current.isEmpty || context.measureText(candidate, font) <= maxWidth {
                current = candidate
                index += 1
            } else {
                // `current` is already the last allowed line — stop, leaving
                // the remaining words for the ellipsis below
                if let maxLines, lines.count == maxLines - 1 { break }
                lines.append(current)
                current = ""
            }
        }
        if !current.isEmpty { lines.append(current) }

        // Words left over: the final line reads as "more follows"
        if index < words.count, let last = lines.popLast() {
            lines.append(last.ensuringEllipsis(font: font, maxWidth: maxWidth, context: context))
        }

        // Over-long single words still need to fit the width
        return lines.map { truncate($0, font: font, maxWidth: maxWidth, context: context) }
    }
}

private extension String {
    func trimmingTrailingSpaces() -> String {
        var s = self
        while s.last == " " { s.removeLast() }
        return s
    }

    /// Forces a trailing ellipsis (the truncated last line of a clipped
    /// paragraph must read as "more follows" even if it happened to fit).
    func ensuringEllipsis(font: MUIFont, maxWidth: Float, context: MUIContext) -> String {
        if hasSuffix("…") { return self }
        var base = trimmingTrailingSpaces()
        while !base.isEmpty, context.measureText(base + "…", font) > maxWidth {
            base.removeLast()
        }
        return base.trimmingTrailingSpaces() + "…"
    }
}

// MARK: - Multiline Text

/// A wrapped paragraph laid out top-down from `frame.minY`, clipped to
/// `maxLines` (and to the lines that fit in `frame.height`).
public struct MUIMultilineText: MUIWidget {
    public let id: MUIID
    public var text: String
    public var frame: MUIRect
    /// nil = theme body font.
    public var font: MUIFont?
    /// nil = theme text color.
    public var color: MUIColor?
    public var lineHeight: Float
    public var maxLines: Int?
    public var hAlign: MUIHorizontalAlignment

    public init(id: MUIID, _ text: String, frame: MUIRect, font: MUIFont? = nil,
                color: MUIColor? = nil, lineHeight: Float, maxLines: Int? = nil,
                hAlign: MUIHorizontalAlignment = .leading) {
        self.id = id
        self.text = text
        self.frame = frame
        self.font = font
        self.color = color
        self.lineHeight = lineHeight
        self.maxLines = maxLines
        self.hAlign = hAlign
    }

    public func emit(into list: inout MUIDrawList, context: MUIContext) {
        guard lineHeight > 0 else { return }
        let font = font ?? context.theme.bodyFont
        let fitting = max(1, Int(frame.height / lineHeight))
        let limit = min(maxLines ?? fitting, fitting)
        let lines = MUITextLayout.wrap(text, font: font, maxWidth: frame.width,
                                       maxLines: limit, context: context)
        let x: Float
        switch hAlign {
        case .leading:  x = frame.minX
        case .center:   x = frame.midX
        case .trailing: x = frame.maxX
        }
        for (index, line) in lines.enumerated() {
            list.addText(MUITextCmd(
                text: line,
                font: font,
                position: MUIPoint(x: x, y: frame.minY + lineHeight * Float(index)),
                color: color ?? context.theme.textColor,
                hAlign: hAlign,
                vAlign: .top))
        }
    }
}
