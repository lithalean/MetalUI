//
//  MetalUI.swift
//  MetalUI
//
//  Umbrella: public entry types for the kit — MUIID, MUIWidget, MUIScene,
//  MUIContext, and the scene result builder.
//
//  MetalUI is a standalone, zero-dependency, retained-mode UI kit for
//  full-screen Metal applications. Features build a declarative MUIScene
//  from their own @Observable state; MUIRenderer resolves layout, retains
//  per-widget state across frames, and draws the whole scene in one render
//  pass (see Docs/MetalUIDesign.md).
//

import simd

// MARK: - Identity

/// Stable widget identity. The retained state store (animation phase, focus,
/// scroll — Phase 1+) is keyed by MUIID, so ids must be stable across frames
/// for animation/focus to work. Typed wrapper over a string (design doc
/// §18.3); optimize the representation later if profiling demands.
nonisolated public struct MUIID: Hashable, Sendable, ExpressibleByStringLiteral, CustomStringConvertible {
    public let raw: String

    public init(_ raw: String) {
        self.raw = raw
    }

    public init(stringLiteral value: String) {
        self.raw = value
    }

    public var description: String { raw }
}

// MARK: - Context

/// Per-frame inputs a widget needs to emit itself: the viewport, the theme,
/// the retained animation store, and the focus engine. The renderer owns
/// the store/focus across frames; standalone contexts (tests) get fresh
/// ones by default.
public struct MUIContext {
    public let viewportSize: MUISize
    public let theme: MUITheme
    public let store: MUIRetainedStore
    public let focus: MUIFocusEngine
    /// Text width in layout units for a (text, font) pair. The renderer
    /// backs this with its glyph atlases; standalone contexts get a rough
    /// approximation (fine for tests that don't assert on text geometry).
    public let measureText: (String, MUIFont) -> Float
    /// Vertical font metrics in layout units (atlas-backed in the renderer).
    public let fontMetrics: (MUIFont) -> MUIFontMetrics
    /// Retained scroll offsets; scroll views register with it while emitting.
    public let scroll: MUIScrollEngine
    /// Pixels per layout unit (2 on a Retina display when the host lays out
    /// in points). Lets widgets snap hairlines and size image decodes.
    public let contentScale: Float
    /// Seconds (monotonic) at this frame, for time-driven animation.
    public let time: Double
    private let redrawRequest: (() -> Void)?

    public init(viewportSize: MUISize, theme: MUITheme,
                store: MUIRetainedStore, focus: MUIFocusEngine,
                measureText: ((String, MUIFont) -> Float)? = nil,
                fontMetrics: ((MUIFont) -> MUIFontMetrics)? = nil,
                scroll: MUIScrollEngine = MUIScrollEngine(),
                contentScale: Float = 1,
                time: Double = 0,
                requestRedraw: (() -> Void)? = nil) {
        self.viewportSize = viewportSize
        self.theme = theme
        self.store = store
        self.focus = focus
        self.measureText = measureText
            ?? { text, font in Float(text.count) * font.pointSize * 0.55 }
        self.fontMetrics = fontMetrics ?? { font in
            MUIFontMetrics(ascent: font.pointSize * 0.8, descent: font.pointSize * 0.2,
                           lineHeight: font.pointSize * 1.2)
        }
        self.scroll = scroll
        self.contentScale = contentScale
        self.time = time
        self.redrawRequest = requestRedraw
    }

    /// Asks the host for another frame after this one — for time-driven
    /// animation (spinners) and layout that settles a frame late. Hosts that
    /// render continuously can ignore it.
    public func requestRedraw() {
        redrawRequest?()
    }

    /// One device pixel in layout units (hairline width).
    public var pixel: Float { 1 / max(contentScale, 1) }

    /// Standalone context with fresh store/focus (tests, one-off emission).
    public init(viewportSize: MUISize, theme: MUITheme) {
        self.init(viewportSize: viewportSize, theme: theme,
                  store: MUIRetainedStore(), focus: MUIFocusEngine())
    }

    public var bounds: MUIRect {
        MUIRect(x: 0, y: 0, width: viewportSize.width, height: viewportSize.height)
    }

    /// Retained-animation convenience: declare a target for (id, key) and
    /// get back this frame's animated value.
    public func animate(_ id: MUIID, _ key: String, to target: Float,
                        curve: MUIAnimationCurve = .standard,
                        initial: Float? = nil) -> Float {
        store.animate(id, key, to: target, curve: curve, initial: initial)
    }
}

// MARK: - Widget

/// A value-type description of one piece of UI. Widgets describe intent and
/// emit primitives; they never own GPU state (design doc §8).
public protocol MUIWidget {
    var id: MUIID { get }
    func emit(into list: inout MUIDrawList, context: MUIContext)
}

// MARK: - Scene

/// The whole-frame description a host hands to MUIRenderer. Rebuilt from
/// feature state each update; cheap value types only.
public struct MUIScene {
    public var widgets: [any MUIWidget]

    public init(widgets: [any MUIWidget] = []) {
        self.widgets = widgets
    }

    public init(@MUISceneBuilder _ content: () -> [any MUIWidget]) {
        self.widgets = content()
    }

    public func emit(into list: inout MUIDrawList, context: MUIContext) {
        for widget in widgets {
            widget.emit(into: &list, context: context)
        }
    }
}

// MARK: - Scene Builder

@resultBuilder
public enum MUISceneBuilder {
    public static func buildBlock(_ components: [any MUIWidget]...) -> [any MUIWidget] {
        components.flatMap { $0 }
    }

    public static func buildExpression(_ widget: some MUIWidget) -> [any MUIWidget] {
        [widget]
    }

    public static func buildExpression(_ widgets: [any MUIWidget]) -> [any MUIWidget] {
        widgets
    }

    public static func buildOptional(_ component: [any MUIWidget]?) -> [any MUIWidget] {
        component ?? []
    }

    public static func buildEither(first component: [any MUIWidget]) -> [any MUIWidget] {
        component
    }

    public static func buildEither(second component: [any MUIWidget]) -> [any MUIWidget] {
        component
    }

    public static func buildArray(_ components: [[any MUIWidget]]) -> [any MUIWidget] {
        components.flatMap { $0 }
    }
}
