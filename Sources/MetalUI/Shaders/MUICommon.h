//
//  MUICommon.h
//  MetalUI
//
//  Uniform / instance structs shared by the MetalUI shaders. This header is
//  the layout source of truth for the GPU-facing types; the Swift mirrors
//  live in Render/MUIGPUTypes.swift and are stride/offset-checked by
//  MetalUITests/MUIGPUTypeTests. (SPM cannot share one header between a
//  Swift target and MSL without an extra C target, so the structs are
//  mirrored — if you change anything here, change the Swift mirror and the
//  tests will catch drift.)
//
//  Coordinate convention: instance data is in layout units, origin TOP-LEFT,
//  +Y down. The vertex shaders convert to Metal NDC:
//      pixel = position * pointScale
//      ndc.x = pixel.x / viewportSize.x * 2 - 1
//      ndc.y = 1 - pixel.y / viewportSize.y * 2
//

#ifndef MUICommon_h
#define MUICommon_h

#include <simd/simd.h>

/// Per-frame uniforms (buffer 1 in every MetalUI shader).
typedef struct {
    simd_float2 viewportSize;   // drawable size in pixels
    float pointScale;           // layout units -> pixels (1 when layout is in drawable pixels)
    float _pad0;
} MUIFrameUniforms;             // 16 bytes

/// One rounded-rect panel (instanced; buffer 0). borderWidth 0 = no border.
typedef struct {
    simd_float2 center;         // panel center, layout units, top-left origin
    simd_float2 halfSize;       // panel half extents
    simd_float4 fillColor;
    simd_float4 borderColor;
    float cornerRadius;
    float borderWidth;
    simd_float2 _pad0;
} MUIPanelInstance;             // 64 bytes, 16-aligned

/// One glyph quad (instanced; buffer 0). Samples the r8 coverage atlas.
typedef struct {
    simd_float2 origin;         // quad top-left, layout units
    simd_float2 size;           // quad size, layout units
    simd_float4 uvRect;         // atlas UV: x, y, width, height (0-1)
    simd_float4 color;
} MUIGlyphInstance;             // 48 bytes, 16-aligned

/// One selection indicator (instanced; buffer 0). SDF rounded rect fill —
/// kept separate from MUIPanelInstance as the seam for indicator variants
/// (pulse, glow) without touching the panel pipeline.
typedef struct {
    simd_float2 center;         // layout units, top-left origin
    simd_float2 halfSize;
    simd_float4 color;
    float cornerRadius;
    float _pad0;
    simd_float2 _pad1;
} MUIIndicatorInstance;         // 48 bytes, 16-aligned

/// One textured quad (instanced; buffer 0). Samples a premultiplied BGRA
/// texture; `isTemplate` != 0 uses only its alpha, filled with `tint`.
typedef struct {
    simd_float2 origin;         // quad top-left, layout units
    simd_float2 size;           // quad size, layout units
    simd_float4 uvRect;         // texture UV: x, y, width, height (0-1, top-left)
    simd_float4 tint;           // template fill color
    float cornerRadius;         // rounded-corner mask, layout units
    float isTemplate;
    float opacity;
    float _pad0;
} MUIImageInstance;             // 64 bytes, 16-aligned

/// One glass pane (instanced; buffer 0). Samples the blurred backdrop
/// (everything drawn before it) inside an SDF rounded rect.
typedef struct {
    simd_float2 center;         // layout units, top-left origin
    simd_float2 halfSize;
    simd_float4 tint;           // laid over the backdrop; alpha = strength
    float cornerRadius;
    float saturation;           // 1 = unchanged
    float rim;                  // specular edge highlight strength
    float refraction;           // edge lens bend, layout units
} MUIMaterialInstance;          // 48 bytes, 16-aligned

#endif /* MUICommon_h */
