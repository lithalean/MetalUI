//
//  MUILevelGauge.swift
//  MetalUI
//
//  Compact pieces for dense readouts such as menu bar items:
//  - MUILevelGauge: an outlined "battery" gauge with an inset fill that
//    rises from the bottom (or grows from the left).
//  - MUIStackedText: a short label written top to bottom, one character
//    per line ("C", "P", "U").
//
//  Both are drawn crisp (snapped to device pixels, full-alpha edges), so they
//  hold up at menu bar size.
//

// MARK: - Level gauge

/// An outlined gauge with an inset fill: `[▯]` filling bottom to top, or left
/// to right. The fill stacks `segments` like `MUIMeter`.
public struct MUILevelGauge: MUIWidget {

    public let id: MUIID
    public var frame: MUIRect
    /// Stacked from the start of the axis; each segment's `values.last` is its value.
    public var segments: [MUIGraphSeries]
    public var axis: MUIMeter.Axis
    public var maxValue: Float
    public var outlineColor: MUIColor
    /// Outline thickness in points; nil = one device pixel.
    public var outlineWidth: Float?
    /// Corner radius of the outline. The fill's radius is this minus the inset.
    public var cornerRadius: Float
    /// Space between the outline's inner edge and the fill.
    public var inset: Float
    /// Shown behind the fill, inside the outline.
    public var track: MUIColor

    public init(id: MUIID, frame: MUIRect, segments: [MUIGraphSeries], axis: MUIMeter.Axis = .vertical,
                maxValue: Float = 1, outlineColor: MUIColor, outlineWidth: Float? = nil,
                cornerRadius: Float = 3, inset: Float = 1.5, track: MUIColor = .clear) {
        self.id = id
        self.frame = frame
        self.segments = segments
        self.axis = axis
        self.maxValue = maxValue
        self.outlineColor = outlineColor
        self.outlineWidth = outlineWidth
        self.cornerRadius = cornerRadius
        self.inset = inset
        self.track = track
    }

    /// Convenience for a single value.
    public init(id: MUIID, frame: MUIRect, value: Float, color: MUIColor, axis: MUIMeter.Axis = .vertical,
                maxValue: Float = 1, outlineColor: MUIColor, outlineWidth: Float? = nil,
                cornerRadius: Float = 3, inset: Float = 1.5, track: MUIColor = .clear) {
        self.init(id: id, frame: frame, segments: [MUIGraphSeries([value], color: color)], axis: axis,
                  maxValue: maxValue, outlineColor: outlineColor, outlineWidth: outlineWidth,
                  cornerRadius: cornerRadius, inset: inset, track: track)
    }

    /// Where the fill goes: inside the outline and the inset.
    public func fillFrame(context: MUIContext) -> MUIRect {
        let outline = max(outlineWidth ?? context.pixel, context.pixel)
        let edge = outline + inset
        return MUIPixelSnap(context).rect(frame.insetBy(dx: edge, dy: edge))
    }

    public func emit(into list: inout MUIDrawList, context: MUIContext) {
        let outline = max(outlineWidth ?? context.pixel, context.pixel)
        list.addCrispPanel(frame, cornerRadius: cornerRadius, color: .clear, context: context,
                           borderWidth: outline, borderColor: outlineColor)
        let fill = fillFrame(context: context)
        guard fill.width > 0, fill.height > 0 else { return }
        MUIMeter(id: MUIID("\(id.raw).fill"), frame: fill, segments: segments, axis: axis, maxValue: maxValue,
                 track: track, cornerRadius: max(cornerRadius - outline - inset, 0.5))
            .emit(into: &list, context: context)
    }
}

// MARK: - Stacked text

/// A short label written top to bottom, one character per line, centered
/// horizontally. The lines share the frame's height evenly.
public struct MUIStackedText: MUIWidget {

    public let id: MUIID
    public var text: String
    public var frame: MUIRect
    public var font: MUIFont?
    public var color: MUIColor?

    public init(id: MUIID, _ text: String, font: MUIFont? = nil, in frame: MUIRect, color: MUIColor? = nil) {
        self.id = id
        self.text = text
        self.frame = frame
        self.font = font
        self.color = color
    }

    /// The rect each character is centered in.
    public var lineFrames: [MUIRect] {
        let count = text.count
        guard count > 0 else { return [] }
        let lineHeight = frame.height / Float(count)
        return (0..<count).map {
            MUIRect(x: frame.minX, y: frame.minY + Float($0) * lineHeight, width: frame.width, height: lineHeight)
        }
    }

    public func emit(into list: inout MUIDrawList, context: MUIContext) {
        for (index, (character, line)) in zip(text, lineFrames).enumerated() {
            MUIText(id: MUIID("\(id.raw).\(index)"), String(character), font: font, centeredIn: line, color: color)
                .emit(into: &list, context: context)
        }
    }
}
