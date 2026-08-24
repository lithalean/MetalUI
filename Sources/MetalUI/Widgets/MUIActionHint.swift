//
//  MUIActionHint.swift
//  MetalUI
//
//  Button prompt hints for the lower bar — "A Select   B Back   Y Close".
//  Reproduces the legacy MenuActionHintRenderer output exactly: one text
//  run, 28pt, white 0.85, three-space separated (per ActionHintConfig).
//

public struct MUIActionPrompt: Hashable, Sendable {
    /// Button glyph text: "A", "B", "X", "Y", …
    public let button: String
    /// Action label: "Select", "Back", "Close", …
    public let label: String

    public init(button: String, label: String) {
        self.button = button
        self.label = label
    }
}

public struct MUIActionHint: MUIWidget {

    public let id: MUIID
    public var prompts: [MUIActionPrompt]
    /// Anchor point; defaults to centered alignment (the lower bar case).
    public var position: MUIPoint
    public var hAlign: MUIHorizontalAlignment
    public var vAlign: MUIVerticalTextAlignment
    /// nil = theme hint font/color.
    public var font: MUIFont?
    public var color: MUIColor?

    public init(id: MUIID, prompts: [MUIActionPrompt], position: MUIPoint,
                hAlign: MUIHorizontalAlignment = .center,
                vAlign: MUIVerticalTextAlignment = .center,
                font: MUIFont? = nil, color: MUIColor? = nil) {
        self.id = id
        self.prompts = prompts
        self.position = position
        self.hAlign = hAlign
        self.vAlign = vAlign
        self.font = font
        self.color = color
    }

    /// Hints optically centered in a rect (the lower bar).
    public init(id: MUIID, prompts: [MUIActionPrompt], centeredIn rect: MUIRect,
                font: MUIFont? = nil, color: MUIColor? = nil) {
        self.init(id: id, prompts: prompts, position: rect.center,
                  font: font, color: color)
    }

    public func emit(into list: inout MUIDrawList, context: MUIContext) {
        guard !prompts.isEmpty else { return }
        // Legacy format: "A Select   B Back   Y Close" (three-space gaps)
        let text = prompts.map { "\($0.button) \($0.label)" }.joined(separator: "   ")
        list.addText(MUITextCmd(
            text: text,
            font: font ?? context.theme.hintFont,
            position: position,
            color: color ?? context.theme.hintColor,
            hAlign: hAlign,
            vAlign: vAlign))
    }
}
