//
//  MUIMenuMetrics.swift
//  MetalUI
//
//  Per-frame layout metrics for the hybrid menus (MUIMenuMode.touch /
//  .gamepad). Ported verbatim in behavior from MercuryEngine's
//  MenuLayoutMetrics (Core/Models/MenuLayoutMetrics.swift) with two changes,
//  per the MetalUI design doc §9:
//
//    1. `MenuMode` becomes `MUIMenuMode` (no MercuryEngine import).
//    2. The HUD anchor constants are injected via `MUIHUDAnchors` instead of
//       hardcoded — they encode the *host app's* HUD geometry. `nil` anchors
//       means an un-flanked / full-screen menu (e.g. character creation).
//
//  Touch mode reproduces the original fixed 1150x832 centered layout.
//  Gamepad mode docks the bars to the top and bottom of the screen; on
//  HUD-flanked screens the bar width is whatever fits between the vitals
//  panel (left) and the minimap (right), and the span is NOT centered —
//  consumers must position on barCenterX. The uniform element scale comes
//  from the bar-height match, clamped by the anchored width and the vertical
//  budget. Un-flanked screens keep the original uniform scale-up.
//
//  LEGACY Y CONVENTION: `upperBarY` / `mainPanelY` / `lowerBarY` are center-Y
//  values in the menu's existing bottom-origin convention (bars symmetric
//  around the viewport center; the legacy text renderers flip internally and
//  rely on that symmetry). They are preserved exactly for migration parity.
//  New MetalUI code should use the top-left-space rect accessors
//  (`upperBarRect` / `mainPanelRect` / `lowerBarRect`) instead.
//

import simd

// MARK: - Menu Mode

nonisolated public enum MUIMenuMode: Hashable, Sendable {
    case touch
    case gamepad
}

// MARK: - HUD Anchors (injected by the host)

/// The host app's HUD geometry that flanks an in-game menu, plus the dock
/// chrome (container height, paddings). Defaults reproduce GameName's HUD
/// (VitalsWindowRenderer / MiniMapCoordinator constants).
nonisolated public struct MUIHUDAnchors: Hashable, Sendable {
    /// Vitals panel left margin + width — the bars start right of this.
    public var vitalsLeftMargin: Float
    public var vitalsWidth: Float
    /// MiniMap panel width + right margin — the bars end left of this.
    public var miniMapWidth: Float
    public var miniMapRightMargin: Float
    /// Vitals/minimap visible panel height (the docked bar height).
    public var containerHeight: Float
    /// Vitals/minimap top margin (dock padding to the screen edges).
    public var edgePadding: Float
    /// Breathing room between the bars and the screen edges on un-flanked screens.
    public var sideMargin: Float
    /// Breathing room between the bars and the flanking HUD panels.
    public var flankGap: Float

    public init(
        vitalsLeftMargin: Float = 16,
        vitalsWidth: Float = 437,
        miniMapWidth: Float = 203,
        miniMapRightMargin: Float = 32,
        containerHeight: Float = 203,
        edgePadding: Float = 50,
        sideMargin: Float = 32,
        flankGap: Float = 64
    ) {
        self.vitalsLeftMargin = vitalsLeftMargin
        self.vitalsWidth = vitalsWidth
        self.miniMapWidth = miniMapWidth
        self.miniMapRightMargin = miniMapRightMargin
        self.containerHeight = containerHeight
        self.edgePadding = edgePadding
        self.sideMargin = sideMargin
        self.flankGap = flankGap
    }

    /// GameName's HUD geometry (the engine's original hardcoded constants).
    public static let gameDefault = MUIHUDAnchors()
}

// MARK: - Menu Metrics

nonisolated public struct MUIMenuMetrics: Sendable {

    // MARK: Base design constants (the touch layout)

    public static let baseBarSize = simd_float2(1150, 80)
    public static let basePanelSize = simd_float2(1150, 832)
    public static let baseSectionGap: Float = 16
    public static let baseSubWindowSize = simd_float2(480, 620)
    public static let baseSubWindowGap: Float = 36
    public static let baseSubWindowVerticalOffset: Float = 40
    public static let basePanelCornerRadius: Float = 16
    public static let baseSubWindowCornerRadius: Float = 16
    public static let baseSubWindowBorderWidth: Float = 8
    public static let baseSubCategoryYOffset: Float = 60   // Icon row below panel top
    public static let baseIndicatorYOffset: Float = 45     // Indicator below icon row

    // Vertical panel budget around the sub-windows in the base design:
    // 832 panel = 146 (icon row area above) + 620 sub-window + 66 (below)
    private static let baseSubWindowTopArea: Float = 146
    private static let baseSubWindowBottomMargin: Float = 66

    // Minimum sub-window content height (base units) the gamepad scale must
    // preserve — roughly two settings list rows. Sub-window content that
    // exceeds the available height scrolls (list component capacity).
    private static let baseMinSubWindowContent: Float = 204

    // MARK: Computed layout

    public let viewportSize: simd_float2
    public let mode: MUIMenuMode
    /// Uniform scale applied to the base design's elements (1.0 in touch
    /// mode). In flanked gamepad mode this is clamped by the anchored bar
    /// width, so bar WIDTHS come from barSize/panelSize — not from scale.
    public let scale: Float

    public let barSize: simd_float2
    public let panelSize: simd_float2
    public let sectionGap: Float

    /// Horizontal center of the menu block (bars, panel, sub-windows, bar
    /// text). Viewport center except in flanked gamepad mode, where it is
    /// the midpoint between the vitals and minimap panels.
    public let barCenterX: Float

    // Center Y positions in the LEGACY bottom-origin convention (see header).
    public let upperBarY: Float
    public let mainPanelY: Float
    public let lowerBarY: Float

    public let subWindowSize: simd_float2
    public let subWindowGap: Float
    public let subWindowVerticalOffset: Float

    public let panelCornerRadius: Float
    public let subWindowCornerRadius: Float
    public let subWindowBorderWidth: Float
    public let subCategoryYOffset: Float
    public let indicatorYOffset: Float

    // MARK: Top-left-space rects (the MetalUI convention)

    public var upperBarRect: MUIRect { rect(legacyCenterY: upperBarY, size: barSize) }
    public var mainPanelRect: MUIRect { rect(legacyCenterY: mainPanelY, size: panelSize) }
    public var lowerBarRect: MUIRect { rect(legacyCenterY: lowerBarY, size: barSize) }

    private func rect(legacyCenterY: Float, size: simd_float2) -> MUIRect {
        // Legacy Y is a bottom-origin center; top-left Y = viewportH - centerY - h/2
        MUIRect(x: barCenterX - size.x * 0.5,
                y: viewportSize.y - legacyCenterY - size.y * 0.5,
                width: size.x, height: size.y)
    }

    // MARK: Factory

    /// `anchors`: the host's HUD geometry for screens flanked by the HUD
    /// (in-game menus: Main Menu, Build). Pass `nil` for full-screen menus
    /// without a HUD (character creation), which keep the uniform scale-up
    /// using the default dock chrome.
    public static func compute(
        viewportSize: simd_float2,
        mode: MUIMenuMode,
        anchors: MUIHUDAnchors? = nil
    ) -> MUIMenuMetrics {
        switch mode {
        case .touch:   return touch(viewportSize: viewportSize)
        case .gamepad: return gamepad(viewportSize: viewportSize, anchors: anchors)
        }
    }

    /// The original fixed layout, centered on the viewport (scale 1)
    private static func touch(viewportSize: simd_float2) -> MUIMenuMetrics {
        let totalHeight = baseBarSize.y + baseSectionGap + basePanelSize.y + baseSectionGap + baseBarSize.y
        let centerY = viewportSize.y * 0.5
        let topOfMenu = centerY + totalHeight * 0.5
        let upperBarY = topOfMenu - baseBarSize.y * 0.5
        let mainPanelY = upperBarY - baseBarSize.y * 0.5 - baseSectionGap - basePanelSize.y * 0.5
        let lowerBarY = mainPanelY - basePanelSize.y * 0.5 - baseSectionGap - baseBarSize.y * 0.5

        return MUIMenuMetrics(
            viewportSize: viewportSize,
            mode: .touch,
            scale: 1,
            barSize: baseBarSize,
            panelSize: basePanelSize,
            sectionGap: baseSectionGap,
            barCenterX: viewportSize.x * 0.5,
            upperBarY: upperBarY,
            mainPanelY: mainPanelY,
            lowerBarY: lowerBarY,
            subWindowSize: baseSubWindowSize,
            subWindowGap: baseSubWindowGap,
            subWindowVerticalOffset: baseSubWindowVerticalOffset,
            panelCornerRadius: basePanelCornerRadius,
            subWindowCornerRadius: baseSubWindowCornerRadius,
            subWindowBorderWidth: baseSubWindowBorderWidth,
            subCategoryYOffset: baseSubCategoryYOffset,
            indicatorYOffset: baseIndicatorYOffset
        )
    }

    /// Bars at the HUD container height, docked top/bottom with the HUD
    /// edge padding. Flanked (anchors != nil): bar width/center anchored
    /// between the vitals and minimap panels. Un-flanked: the original
    /// uniform scale-up. The main panel fills the space between the bars.
    private static func gamepad(viewportSize: simd_float2, anchors: MUIHUDAnchors?) -> MUIMenuMetrics {
        // Un-flanked screens still dock at the standard chrome heights.
        let chrome = anchors ?? .gameDefault
        let hudFlanked = anchors != nil

        let heightScale = chrome.containerHeight / baseBarSize.y

        let barSize: simd_float2
        let barCenterX: Float
        let s: Float

        if hudFlanked {
            // Bar spans the space between the HUD panels (asymmetric:
            // vitals reserve more width left than the minimap does right)
            let leftEdge = chrome.vitalsLeftMargin + chrome.vitalsWidth + chrome.flankGap
            let rightEdge = viewportSize.x - (chrome.miniMapWidth + chrome.miniMapRightMargin + chrome.flankGap)
            let barWidth = max(320, rightEdge - leftEdge)
            barCenterX = leftEdge + barWidth * 0.5
            barSize = simd_float2(barWidth, chrome.containerHeight)

            // Element scale: bar-height match, clamped by the anchored
            // width (text/content shrink with the bar on narrow screens —
            // sub-windows at 996/1150 of the width always fit) AND by the
            // vertical room between the fixed-height bars (short windows
            // shrink the content; excess list content scrolls)
            let widthScale = barWidth / baseBarSize.x
            let verticalBudget = 2 * baseSectionGap
                + baseSubWindowTopArea + baseSubWindowBottomMargin
                + baseMinSubWindowContent
            let verticalFitScale = (viewportSize.y - 2 * (chrome.edgePadding + chrome.containerHeight)) / verticalBudget
            s = max(0.1, min(heightScale, widthScale, verticalFitScale))
        } else {
            // Uniform scale from the bar-height match, clamped so the width
            // still fits AND the sub-windows keep a minimum content height
            let widthScale = (viewportSize.x - 2 * chrome.sideMargin) / baseBarSize.x
            let verticalBudget = 2 * (baseBarSize.y + baseSectionGap)
                + baseSubWindowTopArea + baseSubWindowBottomMargin
                + baseMinSubWindowContent
            let verticalFitScale = (viewportSize.y - 2 * chrome.edgePadding) / verticalBudget
            s = max(0.1, min(heightScale, widthScale, verticalFitScale))
            barSize = simd_float2(baseBarSize.x * s, baseBarSize.y * s)
            barCenterX = viewportSize.x * 0.5
        }

        let gap = baseSectionGap * s

        // Bars dock to the screen edges with the HUD's own padding
        // (symmetric, so the menu's Y convention stays valid)
        let upperBarY = (viewportSize.y - chrome.edgePadding) - barSize.y * 0.5
        let lowerBarY = chrome.edgePadding + barSize.y * 0.5
        let mainPanelY = viewportSize.y * 0.5

        // Main panel fills the space between the bars
        let panelHeight = viewportSize.y - 2 * (chrome.edgePadding + barSize.y + gap)
        let panelSize = simd_float2(barSize.x, panelHeight)

        // Sub-windows keep the scaled icon-row area above and margin below,
        // stretching with the panel (reduces to the base 620 height and +40
        // offset when panelHeight == 832 * s)
        let topArea = baseSubWindowTopArea * s
        let bottomMargin = baseSubWindowBottomMargin * s
        let subWindowSize = simd_float2(baseSubWindowSize.x * s, panelHeight - topArea - bottomMargin)
        let subWindowVerticalOffset = (topArea - bottomMargin) * 0.5

        return MUIMenuMetrics(
            viewportSize: viewportSize,
            mode: .gamepad,
            scale: s,
            barSize: barSize,
            panelSize: panelSize,
            sectionGap: gap,
            barCenterX: barCenterX,
            upperBarY: upperBarY,
            mainPanelY: mainPanelY,
            lowerBarY: lowerBarY,
            subWindowSize: subWindowSize,
            subWindowGap: baseSubWindowGap * s,
            subWindowVerticalOffset: subWindowVerticalOffset,
            panelCornerRadius: basePanelCornerRadius * s,
            subWindowCornerRadius: baseSubWindowCornerRadius * s,
            subWindowBorderWidth: baseSubWindowBorderWidth * s,
            subCategoryYOffset: baseSubCategoryYOffset * s,
            indicatorYOffset: baseIndicatorYOffset * s
        )
    }
}
