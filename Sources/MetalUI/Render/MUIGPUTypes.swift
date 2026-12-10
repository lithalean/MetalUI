//
//  MUIGPUTypes.swift
//  MetalUI
//
//  Swift mirrors of the GPU-facing structs in Shaders/MUICommon.h. The
//  header is the layout source of truth; these mirrors are stride/offset-
//  checked by MetalUITests/MUIGPUTypeTests so drift fails fast. (SPM cannot
//  share one header between a Swift target and MSL without an extra C
//  target — accepted deviation from the single-declaration goal.)
//

import simd

/// Mirror of MUIFrameUniforms (16 bytes).
nonisolated struct MUIFrameUniforms {
    var viewportSize: simd_float2   // drawable size in pixels
    var pointScale: Float           // layout units → pixels
    var _pad0: Float = 0
}

/// Mirror of MUIPanelInstance (64 bytes, 16-aligned).
nonisolated struct MUIPanelInstance {
    var center: simd_float2         // layout units, top-left origin
    var halfSize: simd_float2
    var fillColor: simd_float4
    var borderColor: simd_float4
    var cornerRadius: Float
    var borderWidth: Float
    var _pad0: simd_float2 = .zero
}

/// Mirror of MUIGlyphInstance (48 bytes, 16-aligned).
nonisolated struct MUIGlyphInstance {
    var origin: simd_float2         // quad top-left, layout units
    var size: simd_float2
    var uvRect: simd_float4         // atlas UV: x, y, width, height
    var color: simd_float4
}

/// Mirror of MUIIndicatorInstance (48 bytes, 16-aligned).
nonisolated struct MUIIndicatorInstance {
    var center: simd_float2         // layout units, top-left origin
    var halfSize: simd_float2
    var color: simd_float4
    var cornerRadius: Float
    var _pad0: Float = 0
    var _pad1: simd_float2 = .zero
}

/// Mirror of MUIMaterialInstance (48 bytes, 16-aligned).
nonisolated struct MUIMaterialInstance {
    var center: simd_float2         // layout units, top-left origin
    var halfSize: simd_float2
    var tint: simd_float4
    var cornerRadius: Float
    var saturation: Float
    var rim: Float
    var refraction: Float
}

/// Mirror of MUIImageInstance (64 bytes, 16-aligned).
nonisolated struct MUIImageInstance {
    var origin: simd_float2         // quad top-left, layout units
    var size: simd_float2
    var uvRect: simd_float4         // texture UV: x, y, width, height
    var tint: simd_float4
    var cornerRadius: Float
    var isTemplate: Float
    var opacity: Float
    var _pad0: Float = 0
}
