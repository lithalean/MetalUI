//
//  MUIShaderSmokeTests.swift
//  MetalUITests
//
//  GPU-adjacent smoke checks (per the handoff checklist: verify shaders
//  actually landed in Bundle.module before trusting a green build). Skips
//  quietly on machines without a Metal device; everything else in the suite
//  stays GPU-free.
//

import Testing
import Metal
@testable import MetalUI

@Suite("Shader library smoke")
struct MUIShaderSmokeTests {

    @Test("metallib loads and both pipelines build")
    func metallibAndPipelines() throws {
        guard let device = MTLCreateSystemDefaultDevice() else { return }

        let library = try #require(MUIShaderLibrary.make(device),
                                   "default.metallib missing from Bundle.module")
        #expect(library.makeFunction(name: "mui_panel_vertex") != nil)
        #expect(library.makeFunction(name: "mui_panel_fragment") != nil)
        #expect(library.makeFunction(name: "mui_text_vertex") != nil)
        #expect(library.makeFunction(name: "mui_text_fragment") != nil)

        let cache = MUIPipelineCache(device: device, library: library)
        #expect(cache.pipeline(for: .panel, pixelFormat: .bgra8Unorm) != nil)
        #expect(cache.pipeline(for: .text, pixelFormat: .bgra8Unorm) != nil)
    }

    @Test("system font atlas bakes and measures")
    func fontAtlasBakes() throws {
        guard let device = MTLCreateSystemDefaultDevice() else { return }

        let atlas = try #require(MUIFontAtlas.make(device: device,
                                                   font: .system(pointSize: 32)))
        #expect(atlas.measure("MetalUI") > 0)
        #expect(atlas.ascent > 0)
        #expect(atlas.lineHeight >= atlas.ascent + atlas.descent)

        let quads = atlas.glyphQuads(for: "Av", baselineAt: MUIPoint(x: 100, y: 100))
        #expect(quads.count == 2)
        // Glyph tops sit above the baseline in top-left space (+Y down)
        #expect(quads[0].rect.minY < 100)
        // Pen advances left to right
        #expect(quads[1].rect.minX > quads[0].rect.minX)
    }
}
