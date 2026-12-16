//
//  MUIGraph.swift
//  MetalUI
//
//  Data widgets for monitors and dashboards:
//    • MUIGraph: a history graph of one or more stacked series (oldest
//      sample on the left, newest on the right edge), drawn as columns.
//    • MUIMeter: a single bar showing one or more stacked values.
//    • MUIBarChart: a row of vertical meters in groups (per-core load).
//
//  They emit plain panel rects (no new shader) through `addCrispPanel`
//  (MUIPixelGrid.swift). Edges snap to the device pixel grid and draw at
//  full coverage, so graphs stay crisp at menu bar size (16 pt) and adjacent
//  columns never leave seams.
//

import Foundation

// MARK: - Series

/// One stacked layer of a graph or meter. Values are in the widget's units
/// (see `maxValue`); NaN, infinity and negatives count as 0.
nonisolated public struct MUIGraphSeries: Sendable {
    public var values: [Float]
    public var color: MUIColor

    public init(_ values: [Float], color: MUIColor) {
        self.values = values
        self.color = color
    }
}

// MARK: - Graph

public struct MUIGraph: MUIWidget {

    public enum Style: Sendable {
        /// Columns touch: a filled area (the usual history graph).
        case area
        /// Separate bars with `gap` points between them.
        case bars(gap: Float)
    }

    /// The edge columns grow from.
    public enum Baseline: Sendable {
        /// Columns rise from the bottom edge (the usual graph).
        case bottom
        /// Columns hang from the top edge (the lower half of a mirrored graph).
        case top
    }

    public let id: MUIID
    public var frame: MUIRect
    /// Stacked bottom-up: the first series sits on the baseline.
    public var series: [MUIGraphSeries]
    public var style: Style
    /// Columns across the width. nil = the longest series' count. Series
    /// shorter than this are right-aligned (the graph fills from the right
    /// as samples arrive); longer ones show only their newest values.
    public var slots: Int?
    /// The value that fills the full height. Stacks above it are clipped.
    public var maxValue: Float
    /// Drawn under the columns, with `cornerRadius`.
    public var background: MUIColor
    public var cornerRadius: Float
    /// Space between the frame edge and the columns (keeps them inside a
    /// rounded background).
    public var contentInset: Float
    /// Horizontal guides at these fractions of the height (0 = baseline).
    public var gridLines: [Float]
    public var gridColor: MUIColor
    /// Where columns start. Grid fractions count from here too.
    public var baseline: Baseline = .bottom

    public init(id: MUIID, frame: MUIRect, series: [MUIGraphSeries], style: Style = .area,
                slots: Int? = nil, maxValue: Float = 1,
                background: MUIColor = .clear, cornerRadius: Float = 0, contentInset: Float = 0,
                gridLines: [Float] = [], gridColor: MUIColor = MUIColor(r: 1, g: 1, b: 1, a: 0.08)) {
        self.id = id
        self.frame = frame
        self.series = series
        self.style = style
        self.slots = slots
        self.maxValue = maxValue
        self.background = background
        self.cornerRadius = cornerRadius
        self.contentInset = contentInset
        self.gridLines = gridLines
        self.gridColor = gridColor
    }

    /// Convenience for a single series.
    public init(id: MUIID, frame: MUIRect, values: [Float], color: MUIColor, style: Style = .area,
                slots: Int? = nil, maxValue: Float = 1, background: MUIColor = .clear,
                cornerRadius: Float = 0, contentInset: Float = 0, gridLines: [Float] = [],
                gridColor: MUIColor = MUIColor(r: 1, g: 1, b: 1, a: 0.08)) {
        self.init(id: id, frame: frame, series: [MUIGraphSeries(values, color: color)], style: style,
                  slots: slots, maxValue: maxValue, background: background,
                  cornerRadius: cornerRadius, contentInset: contentInset,
                  gridLines: gridLines, gridColor: gridColor)
    }

    public func emit(into list: inout MUIDrawList, context: MUIContext) {
        list.addCrispPanel(frame, cornerRadius: cornerRadius, color: background, context: context)
        let area = frame.insetBy(dx: contentInset, dy: contentInset)
        guard area.width > 0, area.height > 0 else { return }
        let snap = MUIPixelSnap(context)

        // Distance from the baseline → a y coordinate.
        let fromBottom = baseline == .bottom
        func y(at fraction: Float) -> Float {
            snap(fromBottom ? area.maxY - area.height * fraction : area.minY + area.height * fraction)
        }

        for fraction in gridLines where fraction >= 0 && fraction <= 1 {
            let lineY = min(max(y(at: fraction) - (fromBottom ? 0 : context.pixel), area.minY),
                            area.maxY - context.pixel)
            list.addCrispPanel(MUIRect(x: area.minX, y: lineY, width: area.width, height: context.pixel),
                               color: gridColor, context: context)
        }

        let longest = series.map(\.values.count).max() ?? 0
        let columns = slots ?? longest
        guard columns > 0, longest > 0, maxValue > 0 else { return }
        let slotWidth = area.width / Float(columns)
        let gap: Float
        switch style {
        case .area: gap = 0
        case .bars(let g): gap = min(max(g, 0), slotWidth - context.pixel)
        }

        // Column j counts back from the right edge: j = 0 is the newest.
        let shown = min(columns, longest)
        for back in 0..<shown {
            let right = snap(area.maxX - Float(back) * slotWidth)
            let left = snap(area.maxX - Float(back + 1) * slotWidth + gap)
            guard right - left > 0 else { continue }

            var stacked: Float = 0
            var start = y(at: 0)
            for layer in series {
                let index = layer.values.count - 1 - back
                guard index >= 0 else { continue }
                stacked = min(stacked + Self.clean(layer.values[index]) / maxValue, 1)
                let end = y(at: stacked)
                let top = min(start, end), bottom = max(start, end)
                if bottom - top > 0 {
                    list.addCrispPanel(MUIRect(x: left, y: top, width: right - left, height: bottom - top),
                                       color: layer.color, context: context)
                }
                start = end
            }
        }
    }

    /// NaN, infinity and negative values draw as 0.
    static func clean(_ value: Float) -> Float {
        value.isFinite ? max(value, 0) : 0
    }

    /// The smallest "round" scale at or above `value`: 1, 2 or 5 times a
    /// power of ten (0.5, 1, 2, 5, 10, 20…). For auto-scaling graphs whose
    /// values have no natural maximum (throughput), so the scale steps
    /// instead of jittering with every new peak. Returns `minimum` for
    /// values at or below it.
    public static func niceMaximum(_ value: Float, minimum: Float = 1) -> Float {
        guard value.isFinite, value > minimum else { return minimum }
        let power = pow(10, (log10(value)).rounded(.down))
        for step: Float in [1, 2, 5, 10] where step * power >= value * 0.999_999 {
            return step * power
        }
        return 10 * power
    }
}

// MARK: - Mirrored graph

/// Two histories around a center line: `upper` rises from it, `lower`
/// hangs below it (download over upload, read over write). Both halves
/// share one `maxValue`, so their heights compare directly.
public struct MUIMirroredGraph: MUIWidget {
    public let id: MUIID
    public var frame: MUIRect
    public var upper: [MUIGraphSeries]
    public var lower: [MUIGraphSeries]
    public var slots: Int?
    /// The value that fills one half.
    public var maxValue: Float
    public var background: MUIColor
    public var cornerRadius: Float
    public var contentInset: Float
    /// The center line (clear = none).
    public var axisColor: MUIColor

    public init(id: MUIID, frame: MUIRect, upper: [MUIGraphSeries], lower: [MUIGraphSeries],
                slots: Int? = nil, maxValue: Float = 1, background: MUIColor = .clear,
                cornerRadius: Float = 0, contentInset: Float = 0,
                axisColor: MUIColor = MUIColor(r: 1, g: 1, b: 1, a: 0.12)) {
        self.id = id
        self.frame = frame
        self.upper = upper
        self.lower = lower
        self.slots = slots
        self.maxValue = maxValue
        self.background = background
        self.cornerRadius = cornerRadius
        self.contentInset = contentInset
        self.axisColor = axisColor
    }

    public func emit(into list: inout MUIDrawList, context: MUIContext) {
        list.addCrispPanel(frame, cornerRadius: cornerRadius, color: background, context: context)
        let area = frame.insetBy(dx: contentInset, dy: contentInset)
        guard area.width > 0, area.height > 0 else { return }
        // The halves meet on a device pixel; the axis sits on top of the seam.
        let middle = MUIPixelSnap(context)(area.midY)
        var top = MUIGraph(id: MUIID("\(id.raw).upper"),
                           frame: MUIRect(x: area.minX, y: area.minY, width: area.width, height: middle - area.minY),
                           series: upper, slots: slots, maxValue: maxValue)
        top.baseline = .bottom
        var bottom = MUIGraph(id: MUIID("\(id.raw).lower"),
                              frame: MUIRect(x: area.minX, y: middle, width: area.width, height: area.maxY - middle),
                              series: lower, slots: slots, maxValue: maxValue)
        bottom.baseline = .top
        top.emit(into: &list, context: context)
        bottom.emit(into: &list, context: context)
        list.addCrispPanel(MUIRect(x: area.minX, y: middle - context.pixel,
                                   width: area.width, height: context.pixel),
                           color: axisColor, context: context)
    }
}

// MARK: - Meter

public struct MUIMeter: MUIWidget {

    public enum Axis: Sendable {
        /// Fills left to right.
        case horizontal
        /// Fills bottom to top.
        case vertical
    }

    public let id: MUIID
    public var frame: MUIRect
    /// Stacked from the start of the axis; each segment's `values.last` is
    /// its value (so a meter can share series with a graph).
    public var segments: [MUIGraphSeries]
    public var axis: Axis
    public var maxValue: Float
    public var track: MUIColor
    /// nil = fully rounded ends (half the thickness).
    public var cornerRadius: Float?

    public init(id: MUIID, frame: MUIRect, segments: [MUIGraphSeries], axis: Axis = .horizontal,
                maxValue: Float = 1, track: MUIColor = MUIColor(r: 1, g: 1, b: 1, a: 0.12),
                cornerRadius: Float? = nil) {
        self.id = id
        self.frame = frame
        self.segments = segments
        self.axis = axis
        self.maxValue = maxValue
        self.track = track
        self.cornerRadius = cornerRadius
    }

    /// Convenience for a single value.
    public init(id: MUIID, frame: MUIRect, value: Float, color: MUIColor, axis: Axis = .horizontal,
                maxValue: Float = 1, track: MUIColor = MUIColor(r: 1, g: 1, b: 1, a: 0.12),
                cornerRadius: Float? = nil) {
        self.init(id: id, frame: frame, segments: [MUIGraphSeries([value], color: color)], axis: axis,
                  maxValue: maxValue, track: track, cornerRadius: cornerRadius)
    }

    public func emit(into list: inout MUIDrawList, context: MUIContext) {
        let snap = MUIPixelSnap(context)
        let frame = snap.rect(self.frame)
        let thickness = axis == .horizontal ? frame.height : frame.width
        let length = axis == .horizontal ? frame.width : frame.height
        let radius = min(cornerRadius ?? thickness / 2, thickness / 2)
        list.addCrispPanel(frame, cornerRadius: radius, color: track, context: context)
        guard maxValue > 0, length > 0 else { return }

        // Cumulative end of each segment along the axis (snapped).
        var ends: [Float] = []
        var total: Float = 0
        for segment in segments {
            total = min(total + MUIGraph.clean(segment.values.last ?? 0) / maxValue, 1)
            ends.append(snap(length * total))
        }
        // Each segment is one rounded fill from the start of the meter to its
        // own end, drawn longest first: shorter ones cover the start of
        // longer ones, so only the meter's ends (and a soft join) are round.
        for index in segments.indices.reversed() {
            let span = ends[index]
            guard span > 0 else { continue }
            let rect: MUIRect
            switch axis {
            case .horizontal:
                rect = MUIRect(x: frame.minX, y: frame.minY, width: span, height: frame.height)
            case .vertical:
                rect = MUIRect(x: frame.minX, y: frame.maxY - span, width: frame.width, height: span)
            }
            list.addCrispPanel(rect, cornerRadius: min(radius, span / 2), color: segments[index].color,
                               context: context)
        }
    }
}

// MARK: - Bar chart

/// A row of vertical meters split into groups: one bar per value, a wider
/// gap between groups (e.g. per-core load with performance and efficiency
/// cores apart). Each bar shows its track at full height, so the chart
/// stays visible at 0%. Bars fill the frame's width; edges are snapped to
/// device pixels.
public struct MUIBarChart: MUIWidget {
    public let id: MUIID
    public var frame: MUIRect
    /// Values per group, in the widget's units (see `maxValue`).
    public var groups: [[Float]]
    /// Fill color per group; groups beyond the list use its last color.
    public var colors: [MUIColor]
    public var track: MUIColor
    public var barGap: Float
    public var groupGap: Float
    public var maxValue: Float
    public var cornerRadius: Float?

    public init(id: MUIID, frame: MUIRect, groups: [[Float]], colors: [MUIColor],
                track: MUIColor = MUIColor(r: 1, g: 1, b: 1, a: 0.12),
                barGap: Float = 1, groupGap: Float = 3, maxValue: Float = 1, cornerRadius: Float? = nil) {
        self.id = id
        self.frame = frame
        self.groups = groups
        self.colors = colors.isEmpty ? [.white] : colors
        self.track = track
        self.barGap = barGap
        self.groupGap = groupGap
        self.maxValue = maxValue
        self.cornerRadius = cornerRadius
    }

    /// Width that gives every bar exactly `barWidth` (lay out the frame
    /// with this to get even bars).
    public static func fittingWidth(groupSizes: [Int], barWidth: Float,
                                    barGap: Float = 1, groupGap: Float = 3) -> Float {
        let sizes = groupSizes.filter { $0 > 0 }
        let bars = sizes.reduce(0, +)
        guard bars > 0 else { return 0 }
        return Float(bars) * barWidth + Float(bars - sizes.count) * barGap + Float(sizes.count - 1) * groupGap
    }

    /// The frame each group occupies inside `frame` (e.g. to put a label
    /// over each group), in group order. Empty groups get zero-width rects.
    public static func groupFrames(in frame: MUIRect, groupSizes: [Int],
                                   barGap: Float = 1, groupGap: Float = 3) -> [MUIRect] {
        let bars = groupSizes.reduce(0, +)
        let nonEmpty = groupSizes.filter { $0 > 0 }.count
        guard bars > 0 else { return groupSizes.map { _ in MUIRect(x: frame.minX, y: frame.minY, width: 0, height: frame.height) } }
        let gaps = Float(bars - nonEmpty) * barGap + Float(max(nonEmpty - 1, 0)) * groupGap
        let barWidth = max((frame.width - gaps) / Float(bars), 0)
        var x = frame.minX
        var result: [MUIRect] = []
        for size in groupSizes {
            guard size > 0 else {
                result.append(MUIRect(x: x, y: frame.minY, width: 0, height: frame.height))
                continue
            }
            let width = Float(size) * barWidth + Float(size - 1) * barGap
            result.append(MUIRect(x: x, y: frame.minY, width: width, height: frame.height))
            x += width + groupGap
        }
        return result
    }

    public func emit(into list: inout MUIDrawList, context: MUIContext) {
        let sizes = groups.map(\.count)
        let frames = Self.groupFrames(in: frame, groupSizes: sizes, barGap: barGap, groupGap: groupGap)
        let snap = MUIPixelSnap(context)
        for (groupIndex, values) in groups.enumerated() where !values.isEmpty {
            let groupFrame = frames[groupIndex]
            let barWidth = (groupFrame.width - Float(values.count - 1) * barGap) / Float(values.count)
            let color = colors[min(groupIndex, colors.count - 1)]
            for (index, value) in values.enumerated() {
                let left = snap(groupFrame.minX + Float(index) * (barWidth + barGap))
                let right = snap(groupFrame.minX + Float(index) * (barWidth + barGap) + barWidth)
                guard right > left else { continue }
                MUIMeter(id: MUIID("\(id.raw).\(groupIndex).\(index)"),
                         frame: MUIRect(x: left, y: frame.minY, width: right - left, height: frame.height),
                         value: value, color: color, axis: .vertical, maxValue: maxValue,
                         track: track, cornerRadius: cornerRadius)
                    .emit(into: &list, context: context)
            }
        }
    }
}
