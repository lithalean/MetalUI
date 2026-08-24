//
//  MUIOffscreenRenderTests.swift
//  MetalUITests
//
//  The authoritative "demo renders" gate: drives MUIRenderer's encode core
//  into an offscreen texture and verifies actual pixels — panel fill,
//  sub-window border, and that text coverage landed. Skips quietly without
//  a Metal device.
//

import Testing
import Metal
@testable import MetalUI

@Suite("Offscreen render")
struct MUIOffscreenRenderTests {

    private struct BGRA: Equatable {
        var b: UInt8, g: UInt8, r: UInt8, a: UInt8
    }

    private func renderScene(_ scene: MUIScene, width: Int, height: Int) throws -> ([BGRA], MUIRenderer)? {
        guard let device = MTLCreateSystemDefaultDevice() else { return nil }
        let renderer = try #require(MUIRenderer(device: device))
        renderer.sceneProvider = { _ in scene }

        let texDesc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        texDesc.usage = [.renderTarget]
        texDesc.storageMode = .shared
        let texture = try #require(device.makeTexture(descriptor: texDesc))

        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)

        renderer.render(viewportSize: MUISize(width: Float(width), height: Float(height)),
                        descriptor: pass, pixelFormat: .bgra8Unorm, sampleCount: 1,
                        drawable: nil, waitUntilCompleted: true)

        var pixels = [BGRA](repeating: BGRA(b: 0, g: 0, r: 0, a: 0), count: width * height)
        pixels.withUnsafeMutableBytes { buf in
            texture.getBytes(buf.baseAddress!, bytesPerRow: width * 4,
                             from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        }
        return (pixels, renderer)
    }

    @Test("panel, border, and text pixels land where the scene put them")
    func demoScenePixels() throws {
        let width = 1400, height = 1050
        let panelFrame = MUIRect(x: 200, y: 150, width: 1000, height: 700)
        let subFrame = MUIRect(x: 300, y: 250, width: 400, height: 500)

        let scene = MUIScene {
            MUIPanel(id: "main", frame: panelFrame)
            MUIPanel(id: "sub", frame: subFrame, style: .subWindow)
            MUIText(id: "title", "MetalUI", font: .system(pointSize: 64),
                    centeredIn: MUIRect(x: 800, y: 300, width: 300, height: 100),
                    color: .white)
        }

        guard let (pixels, _) = try renderScene(scene, width: width, height: height) else {
            return   // no Metal device
        }
        func pixel(_ x: Int, _ y: Int) -> BGRA { pixels[y * width + x] }

        // Outside everything: untouched clear
        #expect(pixel(50, 50) == BGRA(b: 0, g: 0, r: 0, a: 0))

        // Main panel interior: #222222 over transparent clear → 0.133 ≈ 34
        let interior = pixel(1000, 800)
        #expect(abs(Int(interior.r) - 34) <= 2, "panel fill r=\(interior.r)")
        #expect(interior.r == interior.g && interior.g == interior.b)
        #expect(interior.a == 255)

        // Sub-window border: ivory ring just inside the edge
        // (border is 8 wide; sample 4 in from the left edge, mid-height)
        let border = pixel(Int(subFrame.minX) + 4, Int(subFrame.midY))
        #expect(border.r > 200 && border.g > 200 && border.b > 200,
                "expected ivory border, got \(border)")

        // Sub-window interior (past the border): dark chrome again
        let subInterior = pixel(Int(subFrame.midX), Int(subFrame.midY))
        #expect(abs(Int(subInterior.r) - 34) <= 2)

        // Text: bright coverage around the title rect's center (950, 350)
        var textHits = 0
        for y in stride(from: 330, to: 375, by: 5) {
            for x in stride(from: 800, to: 1100, by: 4) where pixel(x, y).r > 128 {
                textHits += 1
            }
        }
        #expect(textHits > 10, "expected glyph coverage around the title center, got \(textHits) hits")

        // Rounded corner: the very corner pixel of the panel is outside the SDF
        let corner = pixel(Int(panelFrame.minX) + 1, Int(panelFrame.minY) + 1)
        #expect(corner.a == 0, "corner should be clipped by the rounded rect")
    }

    @Test("indicator renders through the panel path with confirmed tint")
    func indicatorPixels() throws {
        var list = MUIScene(widgets: [])
        _ = list   // scene built via a widget-less draw list isn't possible; use a widget wrapper

        struct RawIndicator: MUIWidget {
            let id: MUIID = "ind"
            func emit(into list: inout MUIDrawList, context: MUIContext) {
                list.addIndicator(MUIIndicatorCmd(
                    rect: MUIRect(x: 100, y: 100, width: 200, height: 100),
                    cornerRadius: 8,
                    color: context.theme.selectionColor,
                    confirmed: true))
            }
        }

        guard let (pixels, _) = try renderScene(MUIScene(widgets: [RawIndicator()]),
                                                width: 400, height: 300) else { return }
        let p = pixels[150 * 400 + 200]   // center of the indicator
        // Confirmed tint is the green variant
        #expect(p.g > p.r && p.g > p.b, "expected green-dominant confirmed tint, got \(p)")
        #expect(p.a == 255)
    }
}
