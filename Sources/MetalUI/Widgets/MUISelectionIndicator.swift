//
//  MUISelectionIndicator.swift
//  MetalUI
//
//  Animated selection indicator: a rounded bar/highlight that glides
//  between targets via retained spring state. Replaces the per-feature
//  *SubCategoryIndicatorRenderer copies (80×4 white bar, radius 2, animated
//  x toward the selected item).
//

public struct MUISelectionIndicator: MUIWidget {

    public let id: MUIID
    /// Where the indicator should be — the widget animates toward it.
    public var target: MUIRect
    /// nil = theme indicator color.
    public var color: MUIColor?
    public var cornerRadius: Float
    public var curve: MUIAnimationCurve
    /// Themeable "confirmed" variant (CreationFeature's green tint).
    public var confirmed: Bool

    public init(id: MUIID, target: MUIRect, color: MUIColor? = nil,
                cornerRadius: Float = 2, curve: MUIAnimationCurve = .standard,
                confirmed: Bool = false) {
        self.id = id
        self.target = target
        self.color = color
        self.cornerRadius = cornerRadius
        self.curve = curve
        self.confirmed = confirmed
    }

    /// The legacy underline bar (width×4 at scale 1; menu 80, creation 70)
    /// centered below a point.
    public static func underline(id: MUIID, below center: MUIPoint,
                                 width: Float = 80, scale: Float = 1,
                                 curve: MUIAnimationCurve = .standard) -> MUISelectionIndicator {
        MUISelectionIndicator(
            id: id,
            target: MUIRect(center: center,
                            size: MUISize(width: width * scale, height: 4 * scale)),
            cornerRadius: 2 * scale,
            curve: curve)
    }

    public func emit(into list: inout MUIDrawList, context: MUIContext) {
        // Position and size each glide independently through retained state
        let x = context.animate(id, "x", to: target.midX, curve: curve)
        let y = context.animate(id, "y", to: target.midY, curve: curve)
        let w = context.animate(id, "w", to: target.width, curve: curve)
        let h = context.animate(id, "h", to: target.height, curve: curve)

        list.addIndicator(MUIIndicatorCmd(
            rect: MUIRect(center: MUIPoint(x: x, y: y), size: MUISize(width: w, height: h)),
            cornerRadius: cornerRadius,
            color: color ?? context.theme.indicatorColor,
            confirmed: confirmed))
    }
}
