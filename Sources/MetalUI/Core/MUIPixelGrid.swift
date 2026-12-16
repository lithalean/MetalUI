//
//  MUIPixelGrid.swift
//  MetalUI
//
//  Pixel-exact panels without touching the panel shader.
//
//  mui_panel_fragment fades alpha over the last device pixel *inside* a
//  shape's edge, so a pixel-aligned rect draws its outer pixel ring at about
//  25% alpha: hairlines look faint, and rects that share an edge leave a seam.
//  Changing the shader would change edges in every MetalUI app, so the fix
//  is opt-in geometry instead. Snap the edges to device pixels, then grow the
//  rect by half a device pixel. The fade then sits centered on the intended
//  edge, so edge pixels draw at full alpha with no bleed (measured at 1× and
//  2×: 255 inside, 0 outside). For rounded rects the radius grows by the same
//  amount, keeping the shape.
//
//  `MUIPanel` and other existing widgets are unchanged. The data widgets
//  (MUIGraph, MUIMeter, MUIBarChart) and MUIRule use this.
//

// MARK: - Snapping

/// Rounds layout values to the device pixel grid of a context.
struct MUIPixelSnap {
    let scale: Float

    init(_ context: MUIContext) {
        scale = max(context.contentScale, 1)
    }

    func callAsFunction(_ value: Float) -> Float {
        (value * scale).rounded() / scale
    }

    /// Each edge rounded to the nearest device pixel.
    func rect(_ rect: MUIRect) -> MUIRect {
        let left = self(rect.minX), right = self(rect.maxX)
        let top = self(rect.minY), bottom = self(rect.maxY)
        return MUIRect(x: left, y: top, width: right - left, height: bottom - top)
    }
}

// MARK: - Crisp panels

extension MUIDrawList {

    /// Adds a filled panel whose edges land on device pixels and draw at full
    /// coverage. Edges are snapped, then the quad is grown by half a device
    /// pixel to cancel the shader's inner edge fade. Draws nothing if the rect
    /// snaps to zero size.
    ///
    /// Use it for anything that must line up exactly: dividers, graph
    /// columns, meters, rects that share an edge. Plain `addPanel` is still
    /// right for soft UI chrome.
    ///
    /// `borderWidth` (points, drawn inside the edge) and `borderColor` add an
    /// outline; with a clear `color` the panel is outline only.
    public mutating func addCrispPanel(_ rect: MUIRect, cornerRadius: Float = 0, color: MUIColor,
                                       context: MUIContext, borderWidth: Float = 0,
                                       borderColor: MUIColor = .clear) {
        let snapped = MUIPixelSnap(context).rect(rect)
        let hasBorder = borderWidth > 0 && borderColor.a > 0
        guard snapped.width > 0, snapped.height > 0, color.a > 0 || hasBorder else { return }
        let half = context.pixel / 2
        let grown = snapped.insetBy(dx: -half, dy: -half)
        let radius = cornerRadius > 0
            ? min(cornerRadius + half, min(grown.width, grown.height) / 2)
            : 0
        // The border band is measured from the grown edge; widen it by the
        // same half pixel so its inner edge lands on a device pixel too.
        addPanel(MUIPanelCmd(rect: grown, cornerRadius: radius, color: color,
                             borderWidth: hasBorder ? MUIPixelSnap(context)(borderWidth) + half : 0,
                             borderColor: hasBorder ? borderColor : .clear))
    }
}

// MARK: - Rule

/// A crisp line: a divider or guide, one device pixel thick by default.
/// `origin` is the line's top-left corner; it and the length snap to device
/// pixels.
public struct MUIRule: MUIWidget {

    public enum Axis: Sendable {
        case horizontal, vertical
    }

    public let id: MUIID
    public var origin: MUIPoint
    public var length: Float
    public var axis: Axis
    public var color: MUIColor
    /// nil = one device pixel.
    public var thickness: Float?

    public init(id: MUIID, origin: MUIPoint, length: Float, axis: Axis = .horizontal,
                color: MUIColor, thickness: Float? = nil) {
        self.id = id
        self.origin = origin
        self.length = length
        self.axis = axis
        self.color = color
        self.thickness = thickness
    }

    public func emit(into list: inout MUIDrawList, context: MUIContext) {
        // Never thinner than one device pixel, or it would snap away.
        let weight = max(thickness ?? context.pixel, context.pixel)
        let rect = switch axis {
        case .horizontal: MUIRect(x: origin.x, y: origin.y, width: length, height: weight)
        case .vertical: MUIRect(x: origin.x, y: origin.y, width: weight, height: length)
        }
        list.addCrispPanel(rect, color: color, context: context)
    }
}
