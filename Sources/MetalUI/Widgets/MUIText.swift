//
//  MUIText.swift
//  MetalUI
//
//  Atlas text run widget. Describes a single-line text run; the renderer
//  resolves glyphs against the CoreText-baked font atlas (Render/MUIFontAtlas)
//  and appends glyph quads to the shared draw list.
//

public struct MUIText: MUIWidget {
    public let id: MUIID
    public var text: String
    /// nil = theme body font.
    public var font: MUIFont?
    public var position: MUIPoint
    /// nil = theme text color.
    public var color: MUIColor?
    public var hAlign: MUIHorizontalAlignment
    public var vAlign: MUIVerticalTextAlignment
    /// When set, the text is shortened with "…" to fit this width.
    public var maxWidth: Float?
    public var truncation: MUITruncation = .tail

    /// One line inside `rect`: vertically centered, aligned horizontally,
    /// and truncated to the rect's width (rows, labels, table cells).
    public init(id: MUIID, _ text: String, font: MUIFont? = nil,
                in rect: MUIRect, color: MUIColor? = nil,
                alignment: MUIHorizontalAlignment = .leading,
                truncation: MUITruncation = .tail) {
        let x: Float
        switch alignment {
        case .leading: x = rect.minX
        case .center: x = rect.midX
        case .trailing: x = rect.maxX
        }
        self.init(id: id, text, font: font, position: MUIPoint(x: x, y: rect.midY),
                  color: color, hAlign: alignment, vAlign: .center)
        self.maxWidth = rect.width
        self.truncation = truncation
    }

    public init(id: MUIID, _ text: String, font: MUIFont? = nil,
                position: MUIPoint, color: MUIColor? = nil,
                hAlign: MUIHorizontalAlignment = .leading,
                vAlign: MUIVerticalTextAlignment = .baseline) {
        self.id = id
        self.text = text
        self.font = font
        self.position = position
        self.color = color
        self.hAlign = hAlign
        self.vAlign = vAlign
    }

    /// Text optically centered in a rect (the common bar/panel label case).
    public init(id: MUIID, _ text: String, font: MUIFont? = nil,
                centeredIn rect: MUIRect, color: MUIColor? = nil) {
        self.init(id: id, text, font: font, position: rect.center,
                  color: color, hAlign: .center, vAlign: .center)
    }

    public func emit(into list: inout MUIDrawList, context: MUIContext) {
        let font = font ?? context.theme.bodyFont
        let text = maxWidth.map { context.truncate(self.text, font: font, maxWidth: $0, mode: truncation) } ?? self.text
        list.addText(MUITextCmd(
            text: text,
            font: font,
            position: position,
            color: color ?? context.theme.textColor,
            hAlign: hAlign,
            vAlign: vAlign
        ))
    }
}
