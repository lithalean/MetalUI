//
//  MUIValueRow.swift
//  MetalUI
//
//  One "label … value" line, the building block of stats panels and legends:
//
//      ● App Memory                 7.4 GB
//
//  The optional swatch is a crisp dot keyed to a graph or meter color. The
//  value is right-aligned and always shown in full; the label takes the
//  room that's left and truncates with "…" if it has to.
//

public struct MUIValueRow: MUIWidget {
    public let id: MUIID
    public var frame: MUIRect
    public var label: String
    public var value: String
    /// A dot before the label (legend rows). nil = no dot, label at minX.
    public var swatch: MUIColor?
    public var labelFont: MUIFont
    public var valueFont: MUIFont
    public var labelColor: MUIColor?
    public var valueColor: MUIColor?

    /// Dot diameter and the space after it.
    public static let swatchSize: Float = 7
    public static let swatchSpacing: Float = 5
    /// Minimum space between the label and the value.
    public static let gap: Float = 8

    /// Fonts default to 12 pt (the value with tabular digits, so it doesn't
    /// jitter as it updates); nil colors use the theme's text color.
    public init(id: MUIID, frame: MUIRect, label: String, value: String, swatch: MUIColor? = nil,
                labelFont: MUIFont = .system(pointSize: 12),
                valueFont: MUIFont = .system(pointSize: 12, monospacedDigits: true),
                labelColor: MUIColor? = nil, valueColor: MUIColor? = nil) {
        self.id = id
        self.frame = frame
        self.label = label
        self.value = value
        self.swatch = swatch
        self.labelFont = labelFont
        self.valueFont = valueFont
        self.labelColor = labelColor
        self.valueColor = valueColor
    }

    public func emit(into list: inout MUIDrawList, context: MUIContext) {
        var labelX = frame.minX
        if let swatch {
            let size = Self.swatchSize
            let dot = MUIRect(x: frame.minX, y: frame.midY - size / 2, width: size, height: size)
            list.addCrispPanel(dot, cornerRadius: size / 2, color: swatch, context: context)
            labelX += size + Self.swatchSpacing
        }
        // +1 so rounding never makes the value truncate itself.
        let valueWidth = min(context.measureText(value, valueFont).rounded(.up) + 1, frame.maxX - labelX)
        MUIText(id: MUIID("\(id.raw).value"), value, font: valueFont,
                in: MUIRect(x: frame.maxX - valueWidth, y: frame.minY, width: valueWidth, height: frame.height),
                color: valueColor, alignment: .trailing)
            .emit(into: &list, context: context)
        let labelWidth = frame.maxX - valueWidth - Self.gap - labelX
        guard labelWidth > 0, !label.isEmpty else { return }
        MUIText(id: MUIID("\(id.raw).label"), label, font: labelFont,
                in: MUIRect(x: labelX, y: frame.minY, width: labelWidth, height: frame.height),
                color: labelColor)
            .emit(into: &list, context: context)
    }
}
