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

nonisolated public struct MUIPanelCmd: Equatable, Sendable {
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

nonisolated public struct MUITextCmd: Equatable, Sendable {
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

nonisolated public struct MUIIndicatorCmd: Equatable, Sendable {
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

/// A pane of glass: everything drawn before it (in emission order), blurred,
/// saturated and tinted inside a rounded rect, with a specular rim and a
/// slight lens bend at the edges. Draws at its place in the list (like a
/// layer break), so what's emitted after it draws on top. A frame with
/// glass renders through an offscreen target; frames without it are
/// unchanged. For an opaque look, draw a panel instead.
nonisolated public struct MUIMaterialCmd: Equatable, Sendable {
    public var rect: MUIRect
    public var cornerRadius: Float
    /// Backdrop blur (Gaussian sigma), layout units.
    public var blur: Float
    /// Color laid over the blurred backdrop; alpha is its strength.
    public var tint: MUIColor
    /// Backdrop saturation: 1 = unchanged, > 1 = more vivid.
    public var saturation: Float
    /// Specular rim strength (0 = none): bright along the top edge.
    public var rim: Float
    /// How far the backdrop bends inward at the edges, layout units.
    public var refraction: Float

    public init(rect: MUIRect, cornerRadius: Float, blur: Float = 24,
                tint: MUIColor = MUIColor(r: 1, g: 1, b: 1, a: 0.08), saturation: Float = 1.6,
                rim: Float = 0.5, refraction: Float = 6) {
        self.rect = rect
        self.cornerRadius = cornerRadius
        self.blur = blur
        self.tint = tint
        self.saturation = saturation
        self.rim = rim
        self.refraction = refraction
    }
}

/// How an image fills its rect once its pixel size is known.
nonisolated public enum MUIContentMode: Hashable, Sendable {
    /// Cover the rect, cropping the overflow (posters, backdrops).
    case fill
    /// Fit inside the rect, preserving aspect (icons, logos).
    case fit
    /// Fit inside the rect, preserving aspect, pinned to the bottom-left
    /// corner instead of centered (title logos beside left-aligned text).
    case fitBottomLeading
    /// Ignore aspect and fill the rect exactly.
    case stretch
}

nonisolated public struct MUIImageCmd: Sendable {
    public var rect: MUIRect
    public var source: MUIImageSource
    public var contentMode: MUIContentMode
    /// Rounded-corner mask applied to the drawn image rect.
    public var cornerRadius: Float
    /// Template rendering: when set, the image's alpha is used as a mask
    /// filled with this color (SF Symbols, monochrome icons).
    public var tint: MUIColor?
    public var opacity: Float

    public init(rect: MUIRect, source: MUIImageSource, contentMode: MUIContentMode = .fit,
                cornerRadius: Float = 0, tint: MUIColor? = nil, opacity: Float = 1) {
        self.rect = rect
        self.source = source
        self.contentMode = contentMode
        self.cornerRadius = cornerRadius
        self.tint = tint
        self.opacity = opacity
    }
}

// MARK: - Primitive

public enum MUIPrimitive {
    case panel(MUIPanelCmd)
    case text(MUITextCmd)
    case indicator(MUIIndicatorCmd)
    /// Push (`some rect`) / pop (`nil`) scissor for lists and grids.
    case clip(MUIRect?)
    /// Feature-owned encoding, run after panels and before indicators/text.
    case custom(MUICustomCmd)
    /// A textured quad (posters, icons). Drawn after panels, before custom
    /// content, indicators, and text.
    case image(MUIImageCmd)
    /// Z-order break: everything emitted after it draws above everything
    /// emitted before it, regardless of primitive kind. (Within one layer
    /// the renderer batches by kind: panels → images → custom → indicators
    /// → text.) Clip changes imply a layer break.
    case layer
    /// Glass over everything drawn so far (see MUIMaterialCmd). Implies a
    /// layer break.
    case material(MUIMaterialCmd)
}

// MARK: - Draw List

public struct MUIDrawList {
    public private(set) var commands: [MUIPrimitive] = []
    /// Current clip stack depth (push/pop must balance by end of frame).
    public private(set) var clipDepth: Int = 0

    public init() {}

    /// True when both lists draw exactly the same thing, command for
    /// command. Lists with images or custom content never compare equal
    /// (their payloads can't be compared), so they always count as changed.
    public func drawsSame(as other: MUIDrawList) -> Bool {
        guard commands.count == other.commands.count else { return false }
        for (a, b) in zip(commands, other.commands) {
            switch (a, b) {
            case (.panel(let x), .panel(let y)): guard x == y else { return false }
            case (.text(let x), .text(let y)): guard x == y else { return false }
            case (.indicator(let x), .indicator(let y)): guard x == y else { return false }
            case (.material(let x), .material(let y)): guard x == y else { return false }
            case (.clip(let x), .clip(let y)): guard x == y else { return false }
            case (.layer, .layer): continue
            default: return false
            }
        }
        return true
    }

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
        guard cmd.rect.width > 0, cmd.rect.height > 0 else { return }
        commands.append(.image(cmd))
    }

    /// A pane of glass over everything emitted so far (see MUIMaterialCmd).
    public mutating func addMaterial(_ cmd: MUIMaterialCmd) {
        guard cmd.rect.width > 0, cmd.rect.height > 0 else { return }
        commands.append(.material(cmd))
    }

    /// Starts a new z-layer (see `MUIPrimitive.layer`).
    public mutating func beginLayer() {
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
