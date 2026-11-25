//
//  MUIImage.metal
//  MetalUI
//
//  Instanced textured quads: posters, artwork, icons. One draw call per
//  texture run. Textures are uploaded premultiplied (Render/MUITextureCache)
//  and un-premultiplied here so they blend with the same straight-alpha
//  src-over state as every other MetalUI pipeline. Template images (SF
//  Symbols) use only their alpha, filled with the tint. An SDF rounded-rect
//  mask gives posters rounded corners.
//

#include <metal_stdlib>
#include "MUICommon.h"
using namespace metal;

struct MUIImageVertexOut {
    float4 position [[position]];
    float2 uv;
    float2 localPosition;        // offset from quad center, layout units
    float2 halfSize [[flat]];
    float4 tint [[flat]];
    float cornerRadius [[flat]];
    float isTemplate [[flat]];
    float opacity [[flat]];
};

static float mui_image_box_sdf(float2 p, float2 halfSize, float radius) {
    float2 q = abs(p) - halfSize + radius;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - radius;
}

vertex MUIImageVertexOut mui_image_vertex(
    uint vid [[vertex_id]],
    uint iid [[instance_id]],
    const device MUIImageInstance* instances [[buffer(0)]],
    constant MUIFrameUniforms& frame [[buffer(1)]]
) {
    constexpr float2 corners[6] = {
        float2(0, 0), float2(1, 0), float2(1, 1),
        float2(1, 1), float2(0, 1), float2(0, 0)
    };

    MUIImageInstance inst = instances[iid];
    float2 corner = corners[vid];
    float2 pos = inst.origin + corner * inst.size;   // layout units, top-left origin

    float2 pixel = pos * frame.pointScale;
    float2 ndc = float2(pixel.x / frame.viewportSize.x * 2.0 - 1.0,
                        1.0 - pixel.y / frame.viewportSize.y * 2.0);

    MUIImageVertexOut out;
    out.position = float4(ndc, 0.0, 1.0);
    out.uv = inst.uvRect.xy + corner * inst.uvRect.zw;
    out.localPosition = (corner - 0.5) * inst.size;
    out.halfSize = inst.size * 0.5;
    out.tint = inst.tint;
    out.cornerRadius = inst.cornerRadius;
    out.isTemplate = inst.isTemplate;
    out.opacity = inst.opacity;
    return out;
}

fragment float4 mui_image_fragment(
    MUIImageVertexOut in [[stage_in]],
    texture2d<float> image [[texture(0)]],
    sampler imageSampler [[sampler(0)]]
) {
    float4 texel = image.sample(imageSampler, in.uv);

    float4 color;
    if (in.isTemplate > 0.5) {
        color = float4(in.tint.rgb, in.tint.a * texel.a);
    } else {
        // Premultiplied → straight alpha for the shared blend state.
        color = texel.a > 0.0 ? float4(texel.rgb / texel.a, texel.a) : float4(0.0);
    }
    color.a *= in.opacity;

    if (in.cornerRadius > 0.0) {
        float dist = mui_image_box_sdf(in.localPosition, in.halfSize, in.cornerRadius);
        float aa = fwidth(dist);
        color.a *= 1.0 - smoothstep(-aa, 0.0, dist);
    }

    if (color.a < 0.002) {
        discard_fragment();
    }
    return color;
}
