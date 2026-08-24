//
//  MUILayout.swift
//  MetalUI
//
//  Small within-panel layout helpers (stacks, centering, cursor) so widgets
//  don't hardcode offsets like the legacy renderers do. Whole-menu layout
//  (bars/panel/sub-windows) comes from MUIMenuMetrics; this layer arranges
//  content *inside* those rects. Top-left convention, +Y down.
//

nonisolated public enum MUIAxis: Hashable, Sendable {
    case horizontal
    case vertical
}

nonisolated public enum MUIAlignment: Hashable, Sendable {
    /// Cross-axis leading edge (left for vstack, top for hstack).
    case leading
    case center
    /// Cross-axis trailing edge (right for vstack, bottom for hstack).
    case trailing
}

nonisolated public enum MUILayout {

    /// Positions `sizes` in a vertical stack from the top of `container`,
    /// spaced by `spacing`, aligned on the cross (horizontal) axis.
    public static func vstack(
        _ sizes: [MUISize], in container: MUIRect,
        spacing: Float = 0, alignment: MUIAlignment = .center
    ) -> [MUIRect] {
        var y = container.minY
        return sizes.map { size in
            let x: Float
            switch alignment {
            case .leading:  x = container.minX
            case .center:   x = container.midX - size.width * 0.5
            case .trailing: x = container.maxX - size.width
            }
            let rect = MUIRect(x: x, y: y, width: size.width, height: size.height)
            y += size.height + spacing
            return rect
        }
    }

    /// Positions `sizes` in a horizontal stack from the leading edge of
    /// `container`, spaced by `spacing`, aligned on the cross (vertical) axis.
    public static func hstack(
        _ sizes: [MUISize], in container: MUIRect,
        spacing: Float = 0, alignment: MUIAlignment = .center
    ) -> [MUIRect] {
        var x = container.minX
        return sizes.map { size in
            let y: Float
            switch alignment {
            case .leading:  y = container.minY
            case .center:   y = container.midY - size.height * 0.5
            case .trailing: y = container.maxY - size.height
            }
            let rect = MUIRect(x: x, y: y, width: size.width, height: size.height)
            x += size.width + spacing
            return rect
        }
    }

    /// Total main-axis extent of `sizes` stacked with `spacing`.
    public static func stackExtent(_ sizes: [MUISize], axis: MUIAxis, spacing: Float) -> Float {
        guard !sizes.isEmpty else { return 0 }
        let content: Float
        switch axis {
        case .horizontal: content = sizes.reduce(0) { $0 + $1.width }
        case .vertical:   content = sizes.reduce(0) { $0 + $1.height }
        }
        return content + spacing * Float(sizes.count - 1)
    }

    /// A rect of `size` centered in `container`.
    public static func centered(_ size: MUISize, in container: MUIRect) -> MUIRect {
        MUIRect(center: container.center, size: size)
    }

    /// Distributes `count` equal cells along `axis` in `container` with
    /// `spacing` between them (e.g. sub-window columns, grid rows).
    public static func split(
        _ container: MUIRect, into count: Int,
        axis: MUIAxis, spacing: Float = 0
    ) -> [MUIRect] {
        guard count > 0 else { return [] }
        let n = Float(count)
        switch axis {
        case .horizontal:
            let w = (container.width - spacing * (n - 1)) / n
            return (0..<count).map { i in
                MUIRect(x: container.minX + Float(i) * (w + spacing), y: container.minY,
                        width: w, height: container.height)
            }
        case .vertical:
            let h = (container.height - spacing * (n - 1)) / n
            return (0..<count).map { i in
                MUIRect(x: container.minX, y: container.minY + Float(i) * (h + spacing),
                        width: container.width, height: h)
            }
        }
    }
}

// MARK: - Cursor

/// A simple top-down / leading-edge layout cursor over a region: take rows
/// or columns off the region one at a time, with optional gaps.
nonisolated public struct MUILayoutCursor: Sendable {
    public private(set) var remaining: MUIRect

    public init(_ region: MUIRect) {
        self.remaining = region
    }

    /// Takes `height` off the top of the remaining region.
    public mutating func row(_ height: Float, gap: Float = 0) -> MUIRect {
        let r = MUIRect(x: remaining.minX, y: remaining.minY,
                        width: remaining.width, height: height)
        let consumed = height + gap
        remaining = MUIRect(x: remaining.minX, y: remaining.minY + consumed,
                            width: remaining.width, height: max(0, remaining.height - consumed))
        return r
    }

    /// Takes `width` off the leading edge of the remaining region.
    public mutating func column(_ width: Float, gap: Float = 0) -> MUIRect {
        let r = MUIRect(x: remaining.minX, y: remaining.minY,
                        width: width, height: remaining.height)
        let consumed = width + gap
        remaining = MUIRect(x: remaining.minX + consumed, y: remaining.minY,
                            width: max(0, remaining.width - consumed), height: remaining.height)
        return r
    }

    /// Skips `length` along the given axis (a spacer).
    public mutating func space(_ length: Float, axis: MUIAxis = .vertical) {
        switch axis {
        case .vertical:   _ = row(length)
        case .horizontal: _ = column(length)
        }
    }
}
