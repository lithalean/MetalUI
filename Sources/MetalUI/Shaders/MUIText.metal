//
//  MUIText.metal
//  MetalUI
//
//  Instanced font-atlas glyph quads. One draw call renders every glyph that
//  shares an atlas texture. Coverage (r8) atlas in v1 — SDF baking is a
//  flagged follow-up (design doc §7/§18.1). Replaces the per-feature copies
//  of the category/label text shaders.
//

#include <metal_stdlib>
#include "MUICommon.h"
using namespace metal;

struct MUITextVertexOut {
    float4 position [[position]];
    float2 uv;
    float4 color [[flat]];
};

vertex MUITextVertexOut mui_text_vertex(
    uint vid [[vertex_id]],
    uint iid [[instance_id]],
    const device MUIGlyphInstance* instances [[buffer(0)]],
    constant MUIFrameUniforms& frame [[buffer(1)]]
) {
    // Unit quad corners (0..1), two triangles
    constexpr float2 corners[6] = {
        float2(0, 0), float2(1, 0), float2(1, 1),
        float2(1, 1), float2(0, 1), float2(0, 0)
    };

    MUIGlyphInstance inst = instances[iid];
    float2 corner = corners[vid];
    float2 pos = inst.origin + corner * inst.size;   // layout units, top-left origin

    float2 pixel = pos * frame.pointScale;
    float2 ndc = float2(pixel.x / frame.viewportSize.x * 2.0 - 1.0,
                        1.0 - pixel.y / frame.viewportSize.y * 2.0);

    MUITextVertexOut out;
    out.position = float4(ndc, 0.0, 1.0);
    // Atlas UV space is also top-left origin (baked that way), so the corner
    // maps straight into the uvRect.
    out.uv = inst.uvRect.xy + corner * inst.uvRect.zw;
    out.color = inst.color;
    return out;
}

fragment float4 mui_text_fragment(
    MUITextVertexOut in [[stage_in]],
    texture2d<float> fontAtlas [[texture(0)]],
    sampler fontSampler [[sampler(0)]]
) {
    // Coverage atlas: grayscale alpha in r
    float coverage = fontAtlas.sample(fontSampler, in.uv).r;

    float4 color = in.color;
    color.a *= coverage;

    if (color.a < 0.01) {
        discard_fragment();
    }

    return color;
}
