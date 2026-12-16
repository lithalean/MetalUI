//
//  MUITheme.swift
//  MetalUI
//
//  Centralizes the visual constants that are currently copy-pasted across
//  MenuFeature / ActionFeature (Build) / CreationFeature. The default theme
//  reproduces today's look so migration is invisible. No magic numbers
//  inside widgets — widgets read the theme (colors, fonts) and
//  MUIMenuMetrics (layout numbers). Metrics own layout; theme owns
//  colors/fonts (design doc §18.2) — corner radii/border widths live on
//  MUIMenuMetrics and are cross-referenced here, not duplicated.
//

import Foundation

// MARK: - Font

/// System font weights (desktop/app UI). Maps onto the platform's
/// `systemFont(ofSize:weight:)`.
nonisolated public enum MUIFontWeight: Hashable, Sendable {
    case regular
    case medium
    case semibold
    case bold
}

/// A font reference the renderer resolves into a glyph atlas. MetalUI ships
/// no fonts — hosts supply font data from their own bundle (design doc §7),
/// or reference an installed/system font by name.
nonisolated public struct MUIFont: Hashable, Sendable {
    public enum Source: Hashable, Sendable {
        case system                 // platform system font
        case named(String)          // installed / registered font by PostScript name
        case data(Data)             // raw .otf/.ttf data from the host's bundle
        /// Platform system font at a weight; optionally with tabular
        /// (monospaced) digits so changing numbers don't jitter.
        case systemWeighted(MUIFontWeight, monospacedDigits: Bool)
    }

    public var source: Source
    public var pointSize: Float

    public init(name: String, pointSize: Float) {
        self.source = .named(name)
        self.pointSize = pointSize
    }

    public init(data: Data, pointSize: Float) {
        self.source = .data(data)
        self.pointSize = pointSize
    }

    public static func system(pointSize: Float) -> MUIFont {
        MUIFont(source: .system, pointSize: pointSize)
    }

    public static func system(pointSize: Float, weight: MUIFontWeight,
                              monospacedDigits: Bool = false) -> MUIFont {
        MUIFont(source: .systemWeighted(weight, monospacedDigits: monospacedDigits), pointSize: pointSize)
    }

    /// Regular weight with optional tabular (monospaced) digits, for
    /// numbers that update in place without jittering.
    public static func system(pointSize: Float, monospacedDigits: Bool) -> MUIFont {
        system(pointSize: pointSize, weight: .regular, monospacedDigits: monospacedDigits)
    }

    private init(source: Source, pointSize: Float) {
        self.source = source
        self.pointSize = pointSize
    }
}

// MARK: - Theme

nonisolated public struct MUITheme: Sendable {

    // Panel chrome (the shared #222222 dark chrome)
    public var panelColor = MUIColor(r: 0.133, g: 0.133, b: 0.133, a: 1.0)     // #222222
    public var subWindowColor = MUIColor(r: 0.133, g: 0.133, b: 0.133, a: 1.0)
    /// Ivory border used by the sub-window / slot chrome
    public var borderColor = MUIColor(r: 0.96, g: 0.95, b: 0.92, a: 0.95)

    // Text
    public var textColor = MUIColor(r: 0.95, g: 0.95, b: 0.95, a: 1.0)
    public var dimTextColor = MUIColor(r: 0.9, g: 0.9, b: 0.9, a: 0.9)
    public var titleColor = MUIColor(r: 0.96, g: 0.96, b: 0.96, a: 1.0)

    // Selection (ivory accents)
    public var selectionColor = MUIColor(r: 0.98, g: 0.97, b: 0.93, a: 1.0)
    /// The "confirmed" indicator tint (CreationFeature's green variant)
    public var confirmedSelectionColor = MUIColor(r: 0.55, g: 0.85, b: 0.55, a: 1.0)
    /// Selection indicator bar (legacy SubCategoryIndicatorConfig)
    public var indicatorColor = MUIColor(r: 1.0, g: 1.0, b: 1.0, a: 0.9)

    // Action hints (legacy ActionHintConfig: 28pt, white 0.85)
    public var hintColor = MUIColor(r: 1.0, g: 1.0, b: 1.0, a: 0.85)
    public var hintFont = MUIFont.system(pointSize: 28)

    // Fonts (hosts override with their bundled .otf data)
    public var titleFont = MUIFont.system(pointSize: 48)
    public var bodyFont = MUIFont.system(pointSize: 32)
    public var captionFont = MUIFont.system(pointSize: 24)

    // Layout numbers live on MUIMenuMetrics (base constants + per-frame
    // scaled values); referenced here for discoverability:
    //   MUIMenuMetrics.basePanelCornerRadius / baseSubWindowCornerRadius
    //   MUIMenuMetrics.baseSubWindowBorderWidth

    public init() {}

    /// The GameName look (also the default).
    public static let game = MUITheme()
}
