//
//  MUIFontAtlas.swift
//  MetalUI
//
//  CoreText-baked glyph atlas (r8 coverage) for Metal text rendering.
//  Coverage atlas in v1 — an SDF bake (CTFontCreatePathForGlyph) is the
//  flagged follow-up for crispness under gamepad-mode scaling (design doc
//  §7/§18.1). Hosts supply font data or a name via MUIFont; MetalUI ships
//  no fonts of its own.
//
//  Baking approach ported from the engine's FontAtlasGenerator (glyph cells
//  padded, CG bottom-origin flip, bearings from the original bounds).
//
//  Glyphs: the common Latin set is baked up front; any other character is
//  baked on first use into the free space of the same texture (with
//  CoreText font fallback for characters the font lacks), so titles like
//  "Amélie" or "WALL·E" render. The bake surface stays alive for that.
//
//  Scale: the atlas is baked at `pointSize × scale` pixels (Retina) while
//  every metric it reports is in layout units, so text is sharp at any
//  content scale. Scale 1 reproduces the original pixel-space atlas exactly.
//

import CoreText
import CoreGraphics
import Foundation
import Metal
import simd
#if canImport(AppKit)
import AppKit
#elseif canImport(UIKit)
import UIKit
#endif

final class MUIFontAtlas {

    struct Glyph {
        let uvRect: simd_float4        // x, y, w, h in atlas UV (top-left origin)
        let cellSize: MUISize          // atlas cell size incl. padding, layout units
        let bearing: MUIPoint          // x: bounds.minX, y: bounds.maxY (baseline → glyph top)
        let advance: Float
    }

    let texture: MTLTexture
    let ascent: Float
    let descent: Float
    let lineHeight: Float
    let pointSize: Float
    /// Atlas pixels per layout unit.
    let scale: Float

    private var glyphs: [Character: Glyph] = [:]
    /// Characters no available font can draw (not retried).
    private var missing: Set<Character> = []
    private let ctFont: CTFont
    /// The persistent bake surface; its memory is the texture's layout
    /// (row 0 = top), so new cells upload straight from it.
    private let context: CGContext
    private let atlasSize: Int
    private var packX: CGFloat
    private var packY: CGFloat
    private var rowHeight: CGFloat = 0

    /// Cell padding in atlas pixels.
    private static let padding: CGFloat = 8
    private static let characterSet =
        "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789 .,!?'-:;\"()&/+%—–…×"

    private init(texture: MTLTexture, ctFont: CTFont, context: CGContext, atlasSize: Int,
                 pointSize: Float, scale: Float) {
        self.texture = texture
        self.ctFont = ctFont
        self.context = context
        self.atlasSize = atlasSize
        self.pointSize = pointSize
        self.scale = scale
        self.ascent = Float(CTFontGetAscent(ctFont)) / scale
        self.descent = Float(CTFontGetDescent(ctFont)) / scale
        self.lineHeight = Float(CTFontGetAscent(ctFont) + CTFontGetDescent(ctFont) + CTFontGetLeading(ctFont)) / scale
        self.packX = Self.padding
        self.packY = Self.padding
    }

    // MARK: - Measurement & layout

    func measure(_ text: String) -> Float {
        var width: Float = 0
        for char in text {
            if let g = glyph(for: char) { width += g.advance }
        }
        return width
    }

    /// Glyph quads for a text run with the baseline starting at `origin`
    /// (top-left space, +Y down). Returns quad rects + atlas UVs.
    ///
    /// Quads are snapped to the atlas pixel grid (= device pixels when the
    /// renderer's contentScale matches): the baseline once for the whole
    /// run, and each glyph's left edge individually while the pen advances
    /// unrounded. Every glyph then samples its cell texel-for-pixel — no
    /// per-glyph resampling blur and no baseline wobble.
    func glyphQuads(for text: String, baselineAt origin: MUIPoint) -> [(rect: MUIRect, uv: simd_float4)] {
        var quads: [(MUIRect, simd_float4)] = []
        quads.reserveCapacity(text.count)
        let pad = Float(Self.padding) / scale
        let baseline = (origin.y * scale).rounded() / scale
        var penX = origin.x
        for char in text {
            guard let g = glyph(for: char) else { continue }
            let rect = MUIRect(
                x: ((penX + g.bearing.x - pad) * scale).rounded() / scale,
                y: baseline - g.bearing.y - pad,
                width: g.cellSize.width,
                height: g.cellSize.height
            )
            quads.append((rect, g.uvRect))
            penX += g.advance
        }
        return quads
    }

    /// Baseline Y for a vertical alignment at anchor `y`.
    func baselineY(for alignment: MUIVerticalTextAlignment, anchorY: Float) -> Float {
        switch alignment {
        case .baseline:   return anchorY
        case .center:     return anchorY + (ascent - descent) * 0.5
        case .top:        return anchorY + ascent
        case .lineCenter: return anchorY - lineHeight * 0.5 + ascent
        }
    }

    // MARK: - Baking

    static func make(device: MTLDevice, font: MUIFont, scale: Float = 1) -> MUIFontAtlas? {
        let scale = max(scale, 1)
        guard let ctFont = makeCTFont(font, pixelSize: CGFloat(font.pointSize * scale)) else { return nil }
        // Scale 1 keeps the original 1024² atlas; Retina glyphs need room.
        let atlasSize = scale > 1 ? 2048 : 1024

        guard let context = CGContext(
            data: nil, width: atlasSize, height: atlasSize,
            bitsPerComponent: 8, bytesPerRow: atlasSize,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else { return nil }
        context.setFillColor(gray: 0, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: atlasSize, height: atlasSize))
        context.setFillColor(gray: 1, alpha: 1)

        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .r8Unorm, width: atlasSize, height: atlasSize, mipmapped: false)
        descriptor.usage = [.shaderRead]
        #if os(iOS) || os(tvOS)
        descriptor.storageMode = .shared
        #else
        descriptor.storageMode = .managed
        #endif
        guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        texture.label = "MetalUI.fontAtlas(\(Int(font.pointSize))pt@\(scale)x)"

        let atlas = MUIFontAtlas(texture: texture, ctFont: ctFont, context: context,
                                 atlasSize: atlasSize, pointSize: font.pointSize, scale: scale)
        for char in characterSet {
            if atlas.bake(char, upload: false) == nil, atlas.isFull {
                assertionFailure("MUIFontAtlas: atlas full, glyphs dropped — raise atlasSize")
                break
            }
        }
        atlas.uploadAll()
        return atlas
    }

    // MARK: - Private

    private var isFull = false

    private func glyph(for char: Character) -> Glyph? {
        if let glyph = glyphs[char] { return glyph }
        if missing.contains(char) || isFull { return nil }
        return bake(char, upload: true)
    }

    /// Rasterizes one character into the next free cell. Returns nil if no
    /// font has it (recorded in `missing`) or the atlas is full.
    @discardableResult
    private func bake(_ char: Character, upload: Bool) -> Glyph? {
        let units = Array(String(char).utf16)
        var ids = [CGGlyph](repeating: 0, count: units.count)
        var font = ctFont
        if !CTFontGetGlyphsForCharacters(font, units, &ids, units.count) || ids[0] == 0 {
            let string = String(char) as CFString
            let fallback = CTFontCreateForString(ctFont, string, CFRange(location: 0, length: CFStringGetLength(string)))
            guard CTFontGetGlyphsForCharacters(fallback, units, &ids, units.count), ids[0] != 0 else {
                missing.insert(char)
                return nil
            }
            font = fallback
        }
        var glyph = ids[0]
        var bounds = CGRect.zero
        CTFontGetBoundingRectsForGlyphs(font, .default, &glyph, &bounds, 1)
        var advance = CGSize.zero
        CTFontGetAdvancesForGlyphs(font, .default, &glyph, &advance, 1)

        // Snap the ink box outward to whole pixels so the pen origin and the
        // baseline land on exact pixel boundaries inside the cell. (Rounding
        // only the cell size, while placing the quad from the fractional
        // bounds, shifted every glyph vertically by a different fraction of
        // a pixel — a wavy baseline.)
        let inkMinX = floor(bounds.minX), inkMaxX = ceil(bounds.maxX)
        let inkMinY = floor(bounds.minY), inkMaxY = ceil(bounds.maxY)

        // Shelf-pack the padded cell.
        let padding = Self.padding
        let cellW = (inkMaxX - inkMinX) + padding * 2
        let cellH = (inkMaxY - inkMinY) + padding * 2
        if packX + cellW > CGFloat(atlasSize) {
            packX = padding
            packY += rowHeight + padding
            rowHeight = 0
        }
        guard packY + cellH <= CGFloat(atlasSize) else {
            isFull = true
            return nil
        }
        let cell = CGRect(x: packX, y: packY, width: cellW, height: cellH)
        packX += cellW + padding
        rowHeight = max(rowHeight, cellH)

        // CG is bottom-origin; the cell rect is top-origin (UV space). The
        // pen sits `padding - inkMinX` in from the cell's left edge and the
        // baseline `padding + inkMaxY` down from its top — both integers,
        // and exactly what `bearing` reports back to glyphQuads.
        var position = CGPoint(x: cell.minX + padding - inkMinX,
                               y: CGFloat(atlasSize) - cell.maxY + padding - inkMinY)
        CTFontDrawGlyphs(font, &glyph, &position, 1, context)

        let size = Float(atlasSize)
        let entry = Glyph(
            uvRect: simd_float4(Float(cell.minX) / size, Float(cell.minY) / size,
                                Float(cell.width) / size, Float(cell.height) / size),
            cellSize: MUISize(width: Float(cell.width) / scale, height: Float(cell.height) / scale),
            bearing: MUIPoint(x: Float(inkMinX) / scale, y: Float(inkMaxY) / scale),
            advance: Float(advance.width) / scale
        )
        glyphs[char] = entry
        if upload { uploadRegion(cell) }
        return entry
    }

    private func uploadAll() {
        guard let data = context.data else { return }
        texture.replace(region: MTLRegionMake2D(0, 0, atlasSize, atlasSize), mipmapLevel: 0,
                        withBytes: data, bytesPerRow: context.bytesPerRow)
    }

    /// Copies one cell (top-origin pixel rect) from the bake surface.
    private func uploadRegion(_ cell: CGRect) {
        guard let data = context.data else { return }
        let x = Int(cell.minX), y = Int(cell.minY)
        let width = min(Int(cell.width), atlasSize - x)
        let height = min(Int(cell.height), atlasSize - y)
        guard width > 0, height > 0 else { return }
        let bytesPerRow = context.bytesPerRow
        texture.replace(region: MTLRegionMake2D(x, y, width, height), mipmapLevel: 0,
                        withBytes: data.advanced(by: y * bytesPerRow + x), bytesPerRow: bytesPerRow)
    }

    private static func makeCTFont(_ font: MUIFont, pixelSize size: CGFloat) -> CTFont? {
        switch font.source {
        case .system:
            return CTFontCreateUIFontForLanguage(.system, size, nil)
        case .named(let name):
            return CTFontCreateWithName(name as CFString, size, nil)
        case .data(let data):
            guard let descriptor = CTFontManagerCreateFontDescriptorFromData(data as CFData) else {
                return nil
            }
            return CTFontCreateWithFontDescriptor(descriptor, size, nil)
        case .systemWeighted(let weight, let monospacedDigits):
            #if canImport(AppKit)
            let platformWeight: NSFont.Weight
            switch weight {
            case .regular: platformWeight = .regular
            case .medium: platformWeight = .medium
            case .semibold: platformWeight = .semibold
            case .bold: platformWeight = .bold
            }
            let platformFont = monospacedDigits
                ? NSFont.monospacedDigitSystemFont(ofSize: size, weight: platformWeight)
                : NSFont.systemFont(ofSize: size, weight: platformWeight)
            return platformFont as CTFont
            #elseif canImport(UIKit)
            let platformWeight: UIFont.Weight
            switch weight {
            case .regular: platformWeight = .regular
            case .medium: platformWeight = .medium
            case .semibold: platformWeight = .semibold
            case .bold: platformWeight = .bold
            }
            let platformFont = monospacedDigits
                ? UIFont.monospacedDigitSystemFont(ofSize: size, weight: platformWeight)
                : UIFont.systemFont(ofSize: size, weight: platformWeight)
            return platformFont as CTFont
            #else
            return CTFontCreateUIFontForLanguage(.system, size, nil)
            #endif
        }
    }
}
