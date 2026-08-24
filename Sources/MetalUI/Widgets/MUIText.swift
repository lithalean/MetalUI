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
        list.addText(MUITextCmd(
            text: text,
            font: font ?? context.theme.bodyFont,
            position: position,
            color: color ?? context.theme.textColor,
            hAlign: hAlign,
            vAlign: vAlign
        ))
    }
}
