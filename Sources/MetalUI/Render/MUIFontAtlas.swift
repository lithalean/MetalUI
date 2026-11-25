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

import CoreText
import CoreGraphics
import Foundation
import Metal
import simd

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

    private let glyphs: [Character: Glyph]
    private static let padding: Float = 8
    private static let characterSet =
        "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789 .,!?'-:;\"()&/+%—–…×"
        + "•·#@*_=[]<>’‘“”éèêëáàâäíìîïóòôöúùûüñçÉÁÓÚÑ"

    private init(texture: MTLTexture, glyphs: [Character: Glyph],
                 ascent: Float, descent: Float, lineHeight: Float, pointSize: Float) {
        self.texture = texture
        self.glyphs = glyphs
        self.ascent = ascent
        self.descent = descent
        self.lineHeight = lineHeight
        self.pointSize = pointSize
    }

    // MARK: - Measurement & layout

    func measure(_ text: String) -> Float {
        var width: Float = 0
        for char in text {
            if let g = glyphs[char] { width += g.advance }
        }
        return width
    }

    /// Glyph quads for a text run with the baseline starting at `origin`
    /// (top-left space, +Y down). Returns quad rects + atlas UVs.
    func glyphQuads(for text: String, baselineAt origin: MUIPoint) -> [(rect: MUIRect, uv: simd_float4)] {
        var quads: [(MUIRect, simd_float4)] = []
        quads.reserveCapacity(text.count)
        var penX = origin.x
        for char in text {
            guard let g = glyphs[char] else { continue }
            let rect = MUIRect(
                x: penX + g.bearing.x - Self.padding,
                y: origin.y - g.bearing.y - Self.padding,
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

    /// Smallest power-of-two atlas (1024…4096) that comfortably fits the
    /// character set at this size — large fonts on 2× drawables (4K tvOS)
    /// overflow a fixed 1024 atlas.
    static func atlasSize(for font: MUIFont) -> Int {
        // Average padded glyph cell ≈ (0.7 em wide × 1.2 em tall) + padding,
        // with headroom for shelf-packing waste.
        let cellW = font.pointSize * 0.7 + Self.padding * 3
        let cellH = font.pointSize * 1.2 + Self.padding * 3
        let needed = cellW * cellH * Float(characterSet.count) * 1.4
        var size = 1024
        while Float(size * size) < needed && size < 4096 {
            size *= 2
        }
        return size
    }

    static func make(device: MTLDevice, font: MUIFont, atlasSize: Int? = nil) -> MUIFontAtlas? {
        let atlasSize = atlasSize ?? Self.atlasSize(for: font)
        guard let ctFont = makeCTFont(font) else { return nil }

        let pointSize = CGFloat(font.pointSize)
        let ascent = CTFontGetAscent(ctFont)
        let descent = CTFontGetDescent(ctFont)
        let leading = CTFontGetLeading(ctFont)
        let padding = CGFloat(Self.padding)

        // Gather glyph ids, bounds, and advances
        var glyphInfos: [(Character, CGGlyph, CGRect, CGSize)] = []
        for char in characterSet {
            var unichar = Array(String(char).utf16)[0]
            var glyph: CGGlyph = 0
            CTFontGetGlyphsForCharacters(ctFont, &unichar, &glyph, 1)
            guard glyph != 0 else { continue }

            var bounds = CGRect.zero
            CTFontGetBoundingRectsForGlyphs(ctFont, .default, &glyph, &bounds, 1)
            var advance = CGSize.zero
            CTFontGetAdvancesForGlyphs(ctFont, .default, &glyph, &advance, 1)
            glyphInfos.append((char, glyph, bounds, advance))
        }

        // Shelf-pack cells into the atlas
        var currentX = padding
        var currentY = padding
        var rowHeight: CGFloat = 0
        var placements: [(Character, CGGlyph, CGRect, CGRect, CGSize)] = []

        for (char, glyph, bounds, advance) in glyphInfos {
            let cellW = ceil(bounds.width) + padding * 2
            let cellH = ceil(bounds.height) + padding * 2

            if currentX + cellW > CGFloat(atlasSize) {
                currentX = padding
                currentY += rowHeight + padding
                rowHeight = 0
            }
            if currentY + cellH > CGFloat(atlasSize) {
                assertionFailure("MUIFontAtlas: atlas full, glyphs dropped — raise atlasSize")
                break
            }

            placements.append((char, glyph, bounds,
                               CGRect(x: currentX, y: currentY, width: cellW, height: cellH),
                               advance))
            currentX += cellW + padding
            rowHeight = max(rowHeight, cellH)
        }

        // Bake coverage into a grayscale context
        let colorSpace = CGColorSpaceCreateDeviceGray()
        guard let cg = CGContext(
            data: nil, width: atlasSize, height: atlasSize,
            bitsPerComponent: 8, bytesPerRow: atlasSize,
            space: colorSpace, bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else { return nil }

        cg.setFillColor(gray: 0, alpha: 1)
        cg.fill(CGRect(x: 0, y: 0, width: atlasSize, height: atlasSize))
        cg.setFillColor(gray: 1, alpha: 1)

        var glyphTable: [Character: Glyph] = [:]

        for (char, glyph, bounds, cell, advance) in placements {
            // CG is bottom-origin; the cell rect is top-origin (UV space).
            // Baseline placement mirrors FontAtlasGenerator exactly.
            let drawX = cell.minX + padding - bounds.minX
            let drawY = CGFloat(atlasSize) - cell.maxY + padding - bounds.minY
            var position = CGPoint(x: drawX, y: drawY)
            var g = glyph
            CTFontDrawGlyphs(ctFont, &g, &position, 1, cg)

            glyphTable[char] = Glyph(
                uvRect: simd_float4(Float(cell.minX) / Float(atlasSize),
                                    Float(cell.minY) / Float(atlasSize),
                                    Float(cell.width) / Float(atlasSize),
                                    Float(cell.height) / Float(atlasSize)),
                cellSize: MUISize(width: Float(cell.width), height: Float(cell.height)),
                bearing: MUIPoint(x: Float(bounds.minX), y: Float(bounds.maxY)),
                advance: Float(advance.width)
            )
        }

        guard let image = cg.makeImage(),
              let texture = makeTexture(device: device, image: image, size: atlasSize) else {
            return nil
        }
        texture.label = "MetalUI.fontAtlas(\(Int(pointSize))pt)"

        return MUIFontAtlas(
            texture: texture,
            glyphs: glyphTable,
            ascent: Float(ascent),
            descent: Float(descent),
            lineHeight: Float(ascent + descent + leading),
            pointSize: font.pointSize
        )
    }

    // MARK: - Private

    private static func makeCTFont(_ font: MUIFont) -> CTFont? {
        let size = CGFloat(font.pointSize)
        switch font.source {
        case .system:
            return CTFontCreateUIFontForLanguage(.system, size, nil)
        case .boldSystem:
            return CTFontCreateUIFontForLanguage(.emphasizedSystem, size, nil)
        case .named(let name):
            return CTFontCreateWithName(name as CFString, size, nil)
        case .data(let data):
            guard let descriptor = CTFontManagerCreateFontDescriptorFromData(data as CFData) else {
                return nil
            }
            return CTFontCreateWithFontDescriptor(descriptor, size, nil)
        }
    }

    private static func makeTexture(device: MTLDevice, image: CGImage, size: Int) -> MTLTexture? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .r8Unorm, width: size, height: size, mipmapped: false)
        descriptor.usage = [.shaderRead]
        #if os(iOS) || os(tvOS)
        descriptor.storageMode = .shared
        #else
        descriptor.storageMode = .managed
        #endif

        guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }

        var pixels = [UInt8](repeating: 0, count: size * size)
        let colorSpace = CGColorSpaceCreateDeviceGray()
        guard let cg = CGContext(
            data: &pixels, width: size, height: size,
            bitsPerComponent: 8, bytesPerRow: size,
            space: colorSpace, bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else { return nil }

        cg.draw(image, in: CGRect(x: 0, y: 0, width: size, height: size))
        texture.replace(region: MTLRegionMake2D(0, 0, size, size),
                        mipmapLevel: 0, withBytes: pixels, bytesPerRow: size)
        return texture
    }
}
