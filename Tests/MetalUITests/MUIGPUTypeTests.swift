//
//  MUIGPUTypeTests.swift
//  MetalUITests
//
//  Guards the Swift mirrors in Render/MUIGPUTypes.swift against the layout
//  source of truth in Shaders/MUICommon.h. If a struct changes on either
//  side, these strides/offsets fail before the GPU reads garbage. No GPU
//  needed — MemoryLayout only.
//

import Testing
@testable import MetalUI

@Suite("GPU struct layout vs MUICommon.h")
struct MUIGPUTypeTests {

    @Test func frameUniformsLayout() {
        #expect(MemoryLayout<MUIFrameUniforms>.stride == 16)
        #expect(MemoryLayout<MUIFrameUniforms>.offset(of: \.viewportSize) == 0)
        #expect(MemoryLayout<MUIFrameUniforms>.offset(of: \.pointScale) == 8)
    }

    @Test func panelInstanceLayout() {
        #expect(MemoryLayout<MUIPanelInstance>.stride == 64)
        #expect(MemoryLayout<MUIPanelInstance>.alignment == 16)
        #expect(MemoryLayout<MUIPanelInstance>.offset(of: \.center) == 0)
        #expect(MemoryLayout<MUIPanelInstance>.offset(of: \.halfSize) == 8)
        #expect(MemoryLayout<MUIPanelInstance>.offset(of: \.fillColor) == 16)
        #expect(MemoryLayout<MUIPanelInstance>.offset(of: \.borderColor) == 32)
        #expect(MemoryLayout<MUIPanelInstance>.offset(of: \.cornerRadius) == 48)
        #expect(MemoryLayout<MUIPanelInstance>.offset(of: \.borderWidth) == 52)
    }

    @Test func glyphInstanceLayout() {
        #expect(MemoryLayout<MUIGlyphInstance>.stride == 48)
        #expect(MemoryLayout<MUIGlyphInstance>.alignment == 16)
        #expect(MemoryLayout<MUIGlyphInstance>.offset(of: \.origin) == 0)
        #expect(MemoryLayout<MUIGlyphInstance>.offset(of: \.size) == 8)
        #expect(MemoryLayout<MUIGlyphInstance>.offset(of: \.uvRect) == 16)
        #expect(MemoryLayout<MUIGlyphInstance>.offset(of: \.color) == 32)
    }

    @Test func indicatorInstanceLayout() {
        #expect(MemoryLayout<MUIIndicatorInstance>.stride == 48)
        #expect(MemoryLayout<MUIIndicatorInstance>.alignment == 16)
        #expect(MemoryLayout<MUIIndicatorInstance>.offset(of: \.center) == 0)
        #expect(MemoryLayout<MUIIndicatorInstance>.offset(of: \.halfSize) == 8)
        #expect(MemoryLayout<MUIIndicatorInstance>.offset(of: \.color) == 16)
        #expect(MemoryLayout<MUIIndicatorInstance>.offset(of: \.cornerRadius) == 32)
    }

    @Test func imageInstanceLayout() {
        // Must match MUIImageInstance in MUICommon.h (64 bytes, 16-aligned)
        #expect(MemoryLayout<MUIImageInstance>.stride == 64)
        #expect(MemoryLayout<MUIImageInstance>.alignment == 16)
        #expect(MemoryLayout<MUIImageInstance>.offset(of: \.origin) == 0)
        #expect(MemoryLayout<MUIImageInstance>.offset(of: \.size) == 8)
        #expect(MemoryLayout<MUIImageInstance>.offset(of: \.uvRect) == 16)
        #expect(MemoryLayout<MUIImageInstance>.offset(of: \.tint) == 32)
        #expect(MemoryLayout<MUIImageInstance>.offset(of: \.cornerRadius) == 48)
        #expect(MemoryLayout<MUIImageInstance>.offset(of: \.isTemplate) == 52)
        #expect(MemoryLayout<MUIImageInstance>.offset(of: \.opacity) == 56)
    }

    @Test func materialInstanceLayout() {
        // Must match MUIMaterialInstance in MUICommon.h (48 bytes, 16-aligned)
        #expect(MemoryLayout<MUIMaterialInstance>.stride == 48)
        #expect(MemoryLayout<MUIMaterialInstance>.alignment == 16)
        #expect(MemoryLayout<MUIMaterialInstance>.offset(of: \.tint) == 16)
        #expect(MemoryLayout<MUIMaterialInstance>.offset(of: \.cornerRadius) == 32)
        #expect(MemoryLayout<MUIMaterialInstance>.offset(of: \.refraction) == 44)
    }
}
