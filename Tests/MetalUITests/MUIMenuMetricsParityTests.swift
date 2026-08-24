//
//  MUIMenuMetricsParityTests.swift
//  MetalUITests
//
//  The Phase 0 gate: MUIMenuMetrics must reproduce the engine's
//  MenuLayoutMetrics exactly. The reference below is a verbatim transcription
//  of MercuryEngine/Sources/MercuryEngine/Core/Models/MenuLayoutMetrics.swift
//  (constants hardcoded independently, so accidental edits to the port's
//  constants are caught too). Every field is compared across a grid of
//  viewport sizes for touch, gamepad flanked, and gamepad un-flanked.
//

import Testing
import simd
@testable import MetalUI

// MARK: - Reference (verbatim transcription of the engine original)

private struct ReferenceMetrics {
    static let baseBarSize = simd_float2(1150, 80)
    static let basePanelSize = simd_float2(1150, 832)
    static let baseSectionGap: Float = 16
    static let baseSubWindowSize = simd_float2(480, 620)
    static let baseSubWindowGap: Float = 36
    static let baseSubWindowVerticalOffset: Float = 40
    static let basePanelCornerRadius: Float = 16
    static let baseSubWindowCornerRadius: Float = 16
    static let baseSubWindowBorderWidth: Float = 8
    static let baseSubCategoryYOffset: Float = 60
    static let baseIndicatorYOffset: Float = 45
    static let baseSubWindowTopArea: Float = 146
    static let baseSubWindowBottomMargin: Float = 66
    static let baseMinSubWindowContent: Float = 204

    static let hudContainerHeight: Float = 203
    static let hudEdgePadding: Float = 50
    static let hudSideMargin: Float = 32
    static let hudFlankGap: Float = 64
    static let hudVitalsLeftMargin: Float = 16
    static let hudVitalsWidth: Float = 437
    static let hudMiniMapWidth: Float = 203
    static let hudMiniMapRightMargin: Float = 32

    var scale: Float = 0
    var barSize = simd_float2()
    var panelSize = simd_float2()
    var sectionGap: Float = 0
    var barCenterX: Float = 0
    var upperBarY: Float = 0
    var mainPanelY: Float = 0
    var lowerBarY: Float = 0
    var subWindowSize = simd_float2()
    var subWindowGap: Float = 0
    var subWindowVerticalOffset: Float = 0
    var panelCornerRadius: Float = 0
    var subWindowCornerRadius: Float = 0
    var subWindowBorderWidth: Float = 0
    var subCategoryYOffset: Float = 0
    var indicatorYOffset: Float = 0

    static func touch(viewportSize: simd_float2) -> ReferenceMetrics {
        let totalHeight = baseBarSize.y + baseSectionGap + basePanelSize.y + baseSectionGap + baseBarSize.y
        let centerY = viewportSize.y * 0.5
        let topOfMenu = centerY + totalHeight * 0.5
        let upperBarY = topOfMenu - baseBarSize.y * 0.5
        let mainPanelY = upperBarY - baseBarSize.y * 0.5 - baseSectionGap - basePanelSize.y * 0.5
        let lowerBarY = mainPanelY - basePanelSize.y * 0.5 - baseSectionGap - baseBarSize.y * 0.5

        var m = ReferenceMetrics()
        m.scale = 1
        m.barSize = baseBarSize
        m.panelSize = basePanelSize
        m.sectionGap = baseSectionGap
        m.barCenterX = viewportSize.x * 0.5
        m.upperBarY = upperBarY
        m.mainPanelY = mainPanelY
        m.lowerBarY = lowerBarY
        m.subWindowSize = baseSubWindowSize
        m.subWindowGap = baseSubWindowGap
        m.subWindowVerticalOffset = baseSubWindowVerticalOffset
        m.panelCornerRadius = basePanelCornerRadius
        m.subWindowCornerRadius = baseSubWindowCornerRadius
        m.subWindowBorderWidth = baseSubWindowBorderWidth
        m.subCategoryYOffset = baseSubCategoryYOffset
        m.indicatorYOffset = baseIndicatorYOffset
        return m
    }

    static func gamepad(viewportSize: simd_float2, hudFlanked: Bool) -> ReferenceMetrics {
        let heightScale = hudContainerHeight / baseBarSize.y

        let barSize: simd_float2
        let barCenterX: Float
        let s: Float

        if hudFlanked {
            let leftEdge = hudVitalsLeftMargin + hudVitalsWidth + hudFlankGap
            let rightEdge = viewportSize.x - (hudMiniMapWidth + hudMiniMapRightMargin + hudFlankGap)
            let barWidth = max(320, rightEdge - leftEdge)
            barCenterX = leftEdge + barWidth * 0.5
            barSize = simd_float2(barWidth, hudContainerHeight)

            let widthScale = barWidth / baseBarSize.x
            let verticalBudget = 2 * baseSectionGap
                + baseSubWindowTopArea + baseSubWindowBottomMargin
                + baseMinSubWindowContent
            let verticalFitScale = (viewportSize.y - 2 * (hudEdgePadding + hudContainerHeight)) / verticalBudget
            s = max(0.1, min(heightScale, widthScale, verticalFitScale))
        } else {
            let widthScale = (viewportSize.x - 2 * hudSideMargin) / baseBarSize.x
            let verticalBudget = 2 * (baseBarSize.y + baseSectionGap)
                + baseSubWindowTopArea + baseSubWindowBottomMargin
                + baseMinSubWindowContent
            let verticalFitScale = (viewportSize.y - 2 * hudEdgePadding) / verticalBudget
            s = max(0.1, min(heightScale, widthScale, verticalFitScale))
            barSize = simd_float2(baseBarSize.x * s, baseBarSize.y * s)
            barCenterX = viewportSize.x * 0.5
        }

        let gap = baseSectionGap * s

        let upperBarY = (viewportSize.y - hudEdgePadding) - barSize.y * 0.5
        let lowerBarY = hudEdgePadding + barSize.y * 0.5
        let mainPanelY = viewportSize.y * 0.5

        let panelHeight = viewportSize.y - 2 * (hudEdgePadding + barSize.y + gap)
        let panelSize = simd_float2(barSize.x, panelHeight)

        let topArea = baseSubWindowTopArea * s
        let bottomMargin = baseSubWindowBottomMargin * s
        let subWindowSize = simd_float2(baseSubWindowSize.x * s, panelHeight - topArea - bottomMargin)
        let subWindowVerticalOffset = (topArea - bottomMargin) * 0.5

        var m = ReferenceMetrics()
        m.scale = s
        m.barSize = barSize
        m.panelSize = panelSize
        m.sectionGap = gap
        m.barCenterX = barCenterX
        m.upperBarY = upperBarY
        m.mainPanelY = mainPanelY
        m.lowerBarY = lowerBarY
        m.subWindowSize = subWindowSize
        m.subWindowGap = baseSubWindowGap * s
        m.subWindowVerticalOffset = subWindowVerticalOffset
        m.panelCornerRadius = basePanelCornerRadius * s
        m.subWindowCornerRadius = baseSubWindowCornerRadius * s
        m.subWindowBorderWidth = baseSubWindowBorderWidth * s
        m.subCategoryYOffset = baseSubCategoryYOffset * s
        m.indicatorYOffset = baseIndicatorYOffset * s
        return m
    }
}

// MARK: - Grid

/// Representative device drawable sizes: iPad 11"/12.9" @2x, 1080p/900p
/// monitors, iPhone landscape, tvOS, plus a deliberately narrow/short window.
nonisolated private let viewports: [simd_float2] = [
    simd_float2(2732, 2048), simd_float2(2388, 1668), simd_float2(2048, 1536),
    simd_float2(1920, 1080), simd_float2(1600, 900), simd_float2(1366, 1024),
    simd_float2(2556, 1179), simd_float2(1280, 720), simd_float2(1000, 700),
    simd_float2(3840, 2160)
]

private func expectMatch(_ m: MUIMenuMetrics, _ r: ReferenceMetrics,
                         _ viewport: simd_float2,
                         sourceLocation: Testing.SourceLocation = #_sourceLocation) {
    // Same formulas in the same order should be bit-identical; exact
    // equality is intentional.
    #expect(m.scale == r.scale, "scale @ \(viewport)", sourceLocation: sourceLocation)
    #expect(m.barSize == r.barSize, "barSize @ \(viewport)", sourceLocation: sourceLocation)
    #expect(m.panelSize == r.panelSize, "panelSize @ \(viewport)", sourceLocation: sourceLocation)
    #expect(m.sectionGap == r.sectionGap, "sectionGap @ \(viewport)", sourceLocation: sourceLocation)
    #expect(m.barCenterX == r.barCenterX, "barCenterX @ \(viewport)", sourceLocation: sourceLocation)
    #expect(m.upperBarY == r.upperBarY, "upperBarY @ \(viewport)", sourceLocation: sourceLocation)
    #expect(m.mainPanelY == r.mainPanelY, "mainPanelY @ \(viewport)", sourceLocation: sourceLocation)
    #expect(m.lowerBarY == r.lowerBarY, "lowerBarY @ \(viewport)", sourceLocation: sourceLocation)
    #expect(m.subWindowSize == r.subWindowSize, "subWindowSize @ \(viewport)", sourceLocation: sourceLocation)
    #expect(m.subWindowGap == r.subWindowGap, "subWindowGap @ \(viewport)", sourceLocation: sourceLocation)
    #expect(m.subWindowVerticalOffset == r.subWindowVerticalOffset, "subWindowVerticalOffset @ \(viewport)", sourceLocation: sourceLocation)
    #expect(m.panelCornerRadius == r.panelCornerRadius, "panelCornerRadius @ \(viewport)", sourceLocation: sourceLocation)
    #expect(m.subWindowCornerRadius == r.subWindowCornerRadius, "subWindowCornerRadius @ \(viewport)", sourceLocation: sourceLocation)
    #expect(m.subWindowBorderWidth == r.subWindowBorderWidth, "subWindowBorderWidth @ \(viewport)", sourceLocation: sourceLocation)
    #expect(m.subCategoryYOffset == r.subCategoryYOffset, "subCategoryYOffset @ \(viewport)", sourceLocation: sourceLocation)
    #expect(m.indicatorYOffset == r.indicatorYOffset, "indicatorYOffset @ \(viewport)", sourceLocation: sourceLocation)
}

// MARK: - Tests

@Suite("MUIMenuMetrics parity vs engine MenuLayoutMetrics")
struct MUIMenuMetricsParityTests {

    @Test("touch mode matches", arguments: viewports)
    func touchParity(viewport: simd_float2) {
        let m = MUIMenuMetrics.compute(viewportSize: viewport, mode: .touch)
        expectMatch(m, ReferenceMetrics.touch(viewportSize: viewport), viewport)
        #expect(m.mode == .touch)
    }

    @Test("gamepad HUD-flanked matches", arguments: viewports)
    func gamepadFlankedParity(viewport: simd_float2) {
        let m = MUIMenuMetrics.compute(viewportSize: viewport, mode: .gamepad,
                                       anchors: .gameDefault)
        expectMatch(m, ReferenceMetrics.gamepad(viewportSize: viewport, hudFlanked: true), viewport)
        #expect(m.mode == .gamepad)
    }

    @Test("gamepad un-flanked matches", arguments: viewports)
    func gamepadUnflankedParity(viewport: simd_float2) {
        let m = MUIMenuMetrics.compute(viewportSize: viewport, mode: .gamepad, anchors: nil)
        expectMatch(m, ReferenceMetrics.gamepad(viewportSize: viewport, hudFlanked: false), viewport)
    }

    @Test("top-left rects agree with the legacy center-Y convention")
    func rectConversion() {
        let viewport = simd_float2(2732, 2048)
        let m = MUIMenuMetrics.compute(viewportSize: viewport, mode: .touch)

        // Legacy Y is a bottom-origin center: top-left rect must flip it.
        #expect(m.upperBarRect.center.x == m.barCenterX)
        #expect(m.upperBarRect.center.y == viewport.y - m.upperBarY)
        #expect(m.mainPanelRect.center.y == viewport.y - m.mainPanelY)
        #expect(m.lowerBarRect.center.y == viewport.y - m.lowerBarY)
        #expect(m.upperBarRect.width == m.barSize.x)
        #expect(m.mainPanelRect.height == m.panelSize.y)

        // Sanity: in top-left space the upper bar must be ABOVE the panel.
        #expect(m.upperBarRect.minY < m.mainPanelRect.minY)
        #expect(m.mainPanelRect.maxY < m.lowerBarRect.maxY + m.barSize.y)
    }

    @Test("flanked bar span is not centered (asymmetric HUD)")
    func flankedAsymmetry() {
        let viewport = simd_float2(2732, 2048)
        let m = MUIMenuMetrics.compute(viewportSize: viewport, mode: .gamepad,
                                       anchors: .gameDefault)
        // Vitals reserve more width than the minimap, so the span center
        // sits right of the viewport center.
        #expect(m.barCenterX > viewport.x * 0.5)
    }
}
