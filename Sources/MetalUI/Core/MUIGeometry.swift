//
//  MUIGeometry.swift
//  MetalUI
//
//  Geometry value types for MetalUI layout and hit-testing.
//
//  THE coordinate convention (used everywhere in MetalUI — layout, draw list,
//  hit-testing, shaders): origin TOP-LEFT, +Y DOWN. Layout units are whatever
//  unit `viewportSize` is expressed in; the game feeds the drawable size in
//  pixels today (matching the legacy renderers), so legacy design constants
//  (1150×832 panel etc.) keep their exact on-screen size. The vertex shaders
//  convert to Metal NDC via MUIFrameUniforms.viewportSize + pointScale.
//

import simd

// MARK: - Point

nonisolated public struct MUIPoint: Hashable, Sendable {
    public var x: Float
    public var y: Float

    public init(x: Float, y: Float) {
        self.x = x
        self.y = y
    }

    public static let zero = MUIPoint(x: 0, y: 0)

    public var simd: simd_float2 { simd_float2(x, y) }
}

// MARK: - Size

nonisolated public struct MUISize: Hashable, Sendable {
    public var width: Float
    public var height: Float

    public init(width: Float, height: Float) {
        self.width = width
        self.height = height
    }

    public init(_ v: simd_float2) {
        self.init(width: v.x, height: v.y)
    }

    public static let zero = MUISize(width: 0, height: 0)

    public var simd: simd_float2 { simd_float2(width, height) }
}

// MARK: - Edge Insets

nonisolated public struct MUIEdgeInsets: Hashable, Sendable {
    public var top: Float
    public var leading: Float
    public var bottom: Float
    public var trailing: Float

    public init(top: Float = 0, leading: Float = 0, bottom: Float = 0, trailing: Float = 0) {
        self.top = top
        self.leading = leading
        self.bottom = bottom
        self.trailing = trailing
    }

    public init(all: Float) {
        self.init(top: all, leading: all, bottom: all, trailing: all)
    }

    public static let zero = MUIEdgeInsets()
}

// MARK: - Rect

nonisolated public struct MUIRect: Hashable, Sendable {
    public var origin: MUIPoint
    public var size: MUISize

    public init(origin: MUIPoint, size: MUISize) {
        self.origin = origin
        self.size = size
    }

    public init(x: Float, y: Float, width: Float, height: Float) {
        self.init(origin: MUIPoint(x: x, y: y), size: MUISize(width: width, height: height))
    }

    public init(center: MUIPoint, size: MUISize) {
        self.init(origin: MUIPoint(x: center.x - size.width * 0.5,
                                   y: center.y - size.height * 0.5),
                  size: size)
    }

    public static let zero = MUIRect(x: 0, y: 0, width: 0, height: 0)

    public var minX: Float { origin.x }
    public var minY: Float { origin.y }
    public var maxX: Float { origin.x + size.width }
    public var maxY: Float { origin.y + size.height }
    public var midX: Float { origin.x + size.width * 0.5 }
    public var midY: Float { origin.y + size.height * 0.5 }
    public var center: MUIPoint { MUIPoint(x: midX, y: midY) }
    public var width: Float { size.width }
    public var height: Float { size.height }

    public func insetBy(dx: Float, dy: Float) -> MUIRect {
        MUIRect(x: minX + dx, y: minY + dy,
                width: size.width - dx * 2, height: size.height - dy * 2)
    }

    public func inset(by insets: MUIEdgeInsets) -> MUIRect {
        MUIRect(x: minX + insets.leading,
                y: minY + insets.top,
                width: size.width - insets.leading - insets.trailing,
                height: size.height - insets.top - insets.bottom)
    }

    public func contains(_ point: MUIPoint) -> Bool {
        point.x >= minX && point.x < maxX && point.y >= minY && point.y < maxY
    }

    public func intersects(_ other: MUIRect) -> Bool {
        minX < other.maxX && maxX > other.minX && minY < other.maxY && maxY > other.minY
    }
}

// MARK: - Anchor

/// Nine-point anchor inside a rect (top-left convention).
nonisolated public enum MUIAnchor: Hashable, Sendable, CaseIterable {
    case topLeading, top, topTrailing
    case leading, center, trailing
    case bottomLeading, bottom, bottomTrailing

    public func point(in rect: MUIRect) -> MUIPoint {
        let x: Float
        switch self {
        case .topLeading, .leading, .bottomLeading: x = rect.minX
        case .top, .center, .bottom:                x = rect.midX
        case .topTrailing, .trailing, .bottomTrailing: x = rect.maxX
        }
        let y: Float
        switch self {
        case .topLeading, .top, .topTrailing:       y = rect.minY
        case .leading, .center, .trailing:          y = rect.midY
        case .bottomLeading, .bottom, .bottomTrailing: y = rect.maxY
        }
        return MUIPoint(x: x, y: y)
    }

    /// Place a rect of `size` so its anchor point coincides with the same
    /// anchor point of `container`.
    public func rect(size: MUISize, in container: MUIRect) -> MUIRect {
        let p = point(in: container)
        let unit = MUIRect(x: 0, y: 0, width: 1, height: 1)
        let u = point(in: unit)   // 0/0.5/1 factors
        return MUIRect(x: p.x - size.width * u.x,
                       y: p.y - size.height * u.y,
                       width: size.width, height: size.height)
    }
}

// MARK: - Color

nonisolated public struct MUIColor: Hashable, Sendable {
    public var r: Float
    public var g: Float
    public var b: Float
    public var a: Float

    public init(r: Float, g: Float, b: Float, a: Float = 1) {
        self.r = r
        self.g = g
        self.b = b
        self.a = a
    }

    public var simd: simd_float4 { simd_float4(r, g, b, a) }

    public func opacity(_ alpha: Float) -> MUIColor {
        MUIColor(r: r, g: g, b: b, a: a * alpha)
    }

    public static let clear = MUIColor(r: 0, g: 0, b: 0, a: 0)
    public static let white = MUIColor(r: 1, g: 1, b: 1)
    public static let black = MUIColor(r: 0, g: 0, b: 0)
}
