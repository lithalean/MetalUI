//
//  MUIDrawList.swift
//  MetalUI
//
//  CPU-side command accumulation. Widgets emit typed primitives into one
//  draw list per frame; MUIRenderer batches them by kind into shared dynamic
//  buffers and encodes the whole list into a single render command encoder
//  (design doc §6). Core stays GPU-free: text commands carry the string +
//  font — glyph resolution against the atlas happens renderer-side.
//

// MARK: - Commands

nonisolated public struct MUIPanelCmd: Sendable {
    public var rect: MUIRect
    public var cornerRadius: Float
    public var color: MUIColor
    /// 0 = no border. Border is drawn inside the shape edge (matching the
    /// legacy menu_subwindow_fragment).
    public var borderWidth: Float
    public var borderColor: MUIColor

    public init(rect: MUIRect, cornerRadius: Float, color: MUIColor,
                borderWidth: Float = 0, borderColor: MUIColor = .clear) {
        self.rect = rect
        self.cornerRadius = cornerRadius
        self.color = color
        self.borderWidth = borderWidth
        self.borderColor = borderColor
    }
}

nonisolated public enum MUIHorizontalAlignment: Hashable, Sendable {
    case leading, center, trailing
}

nonisolated public enum MUIVerticalTextAlignment: Hashable, Sendable {
    /// `position.y` is the text baseline.
    case baseline
    /// Text is optically centered on `position.y` (ascent/descent midpoint).
    case center
    /// `position.y` is the top of the ascent.
    case top
    /// Centered using the full line height (baseline = y − lineHeight/2 +
    /// ascent) — the legacy category-text centering; use for pixel parity.
    case lineCenter
}

nonisolated public struct MUITextCmd: Sendable {
    public var text: String
    public var font: MUIFont
    /// Anchor point in top-left space; interpretation depends on alignment.
    public var position: MUIPoint
    public var color: MUIColor
    public var hAlign: MUIHorizontalAlignment
    public var vAlign: MUIVerticalTextAlignment

    public init(text: String, font: MUIFont, position: MUIPoint, color: MUIColor,
                hAlign: MUIHorizontalAlignment = .leading,
                vAlign: MUIVerticalTextAlignment = .baseline) {
        self.text = text
        self.font = font
        self.position = position
        self.color = color
        self.hAlign = hAlign
        self.vAlign = vAlign
    }
}

nonisolated public struct MUIIndicatorCmd: Sendable {
    public var rect: MUIRect
    public var cornerRadius: Float
    public var color: MUIColor
    /// Themeable "confirmed" variant (CreationFeature's green tint today).
    public var confirmed: Bool

    public init(rect: MUIRect, cornerRadius: Float, color: MUIColor, confirmed: Bool = false) {
        self.rect = rect
        self.cornerRadius = cornerRadius
        self.color = color
        self.confirmed = confirmed
    }
}

/// Host-registered image identity. The pixels live in the renderer-side
/// MUIImageLibrary (Render/), keyed by this ref — Core never touches
/// CGImage/MTLTexture.
nonisolated public struct MUIImageRef: Hashable, Sendable, ExpressibleByStringLiteral, CustomStringConvertible {
    public let raw: String

    public init(_ raw: String) {
        self.raw = raw
    }

    public init(stringLiteral value: String) {
        self.raw = value
    }

    public var description: String { raw }
}

nonisolated public enum MUIImageContentMode: Hashable, Sendable {
    /// Scale to cover the rect, cropping the overflow (centered).
    case fill
    /// Stretch the whole image into the rect, ignoring aspect.
    case stretch
}

nonisolated public struct MUIImageCmd: Sendable {
    public var rect: MUIRect
    public var image: MUIImageRef
    public var cornerRadius: Float
    public var opacity: Float
    public var contentMode: MUIImageContentMode

    public init(rect: MUIRect, image: MUIImageRef, cornerRadius: Float = 0,
                opacity: Float = 1, contentMode: MUIImageContentMode = .fill) {
        self.rect = rect
        self.image = image
        self.cornerRadius = cornerRadius
        self.opacity = opacity
        self.contentMode = contentMode
    }
}

/// Escape hatch for feature-owned Metal content (icon grids, SDF glyph
/// shaders) that must draw inside MetalUI's single render pass. The payload
/// is an opaque hook the renderer interprets (Render/MUICustomContent);
/// Core stays Metal-free.
public struct MUICustomCmd {
    public let id: MUIID
    public let payload: Any

    public init(id: MUIID, payload: Any) {
        self.id = id
        self.payload = payload
    }
}

// MARK: - Primitive

public enum MUIPrimitive {
    case panel(MUIPanelCmd)
    case text(MUITextCmd)
    case indicator(MUIIndicatorCmd)
    /// Textured quad from the host's MUIImageLibrary; drawn after panels,
    /// before custom content, indicators, and text.
    case image(MUIImageCmd)
    /// Push (`some rect`) / pop (`nil`) scissor for lists and grids.
    case clip(MUIRect?)
    /// Feature-owned encoding, run after panels and before indicators/text.
    case custom(MUICustomCmd)
    /// Ends the current batch segment: everything emitted afterwards draws
    /// above everything emitted before, regardless of primitive kind
    /// (overlays, modal panels over a poster grid).
    case layer
}

// MARK: - Draw List

public struct MUIDrawList {
    public private(set) var commands: [MUIPrimitive] = []
    /// Current clip stack depth (push/pop must balance by end of frame).
    public private(set) var clipDepth: Int = 0

    public init() {}

    public mutating func addPanel(_ cmd: MUIPanelCmd) {
        commands.append(.panel(cmd))
    }

    public mutating func addText(_ cmd: MUITextCmd) {
        guard !cmd.text.isEmpty else { return }
        commands.append(.text(cmd))
    }

    public mutating func addIndicator(_ cmd: MUIIndicatorCmd) {
        commands.append(.indicator(cmd))
    }

    public mutating func addCustom(_ cmd: MUICustomCmd) {
        commands.append(.custom(cmd))
    }

    public mutating func addImage(_ cmd: MUIImageCmd) {
        guard cmd.rect.width > 0, cmd.rect.height > 0, cmd.opacity > 0 else { return }
        commands.append(.image(cmd))
    }

    /// Starts a new draw layer above everything emitted so far.
    public mutating func addLayerBreak() {
        commands.append(.layer)
    }

    public mutating func pushClip(_ rect: MUIRect) {
        clipDepth += 1
        commands.append(.clip(rect))
    }

    public mutating func popClip() {
        precondition(clipDepth > 0, "MUIDrawList.popClip without matching pushClip")
        clipDepth -= 1
        commands.append(.clip(nil))
    }

    public var isEmpty: Bool { commands.isEmpty }

    public mutating func removeAll(keepingCapacity: Bool = true) {
        commands.removeAll(keepingCapacity: keepingCapacity)
        clipDepth = 0
    }
}
