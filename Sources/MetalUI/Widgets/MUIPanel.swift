//
//  MUIPanel.swift
//  MetalUI
//
//  Rounded-rect panel widget — the shared dark chrome behind every menu
//  screen (main panel, upper/lower bars, sub-windows). Replaces the
//  per-feature window/sub-window renderers and their shaders.
//

public struct MUIPanel: MUIWidget {

    /// The chrome roles the legacy features draw today. Colors come from the
    /// theme; radii/border widths default to the base design constants and
    /// can be overridden with per-frame scaled values from MUIMenuMetrics.
    public enum Style {
        /// Borderless dark panel (main panel, upper/lower bars).
        case panel
        /// Dark panel with the ivory border (sub-windows).
        case subWindow
        /// Explicit colors/border, bypassing the theme.
        case custom(color: MUIColor, borderWidth: Float, borderColor: MUIColor)
    }

    public let id: MUIID
    public var frame: MUIRect
    public var style: Style
    /// nil = style default (base design corner radius).
    public var cornerRadius: Float?
    /// nil = style default (base design border width, sub-window only).
    public var borderWidth: Float?

    public init(id: MUIID, frame: MUIRect, style: Style = .panel,
                cornerRadius: Float? = nil, borderWidth: Float? = nil) {
        self.id = id
        self.frame = frame
        self.style = style
        self.cornerRadius = cornerRadius
        self.borderWidth = borderWidth
    }

    public func emit(into list: inout MUIDrawList, context: MUIContext) {
        let theme = context.theme
        let radius: Float
        let color: MUIColor
        let border: Float
        let borderColor: MUIColor

        switch style {
        case .panel:
            radius = cornerRadius ?? MUIMenuMetrics.basePanelCornerRadius
            color = theme.panelColor
            border = 0
            borderColor = .clear
        case .subWindow:
            radius = cornerRadius ?? MUIMenuMetrics.baseSubWindowCornerRadius
            color = theme.subWindowColor
            border = borderWidth ?? MUIMenuMetrics.baseSubWindowBorderWidth
            borderColor = theme.borderColor
        case .custom(let c, let bw, let bc):
            radius = cornerRadius ?? MUIMenuMetrics.basePanelCornerRadius
            color = c
            border = borderWidth ?? bw
            borderColor = bc
        }

        list.addPanel(MUIPanelCmd(rect: frame, cornerRadius: radius, color: color,
                                  borderWidth: border, borderColor: borderColor))
    }
}
