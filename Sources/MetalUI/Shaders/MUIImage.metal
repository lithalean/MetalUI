//
//  MUIImage.metal
//  MetalUI
//
//  Instanced textured quads (posters, artwork) with an SDF rounded-corner
//  mask. One draw call per texture; the content mode (aspect-fill crop) is
//  resolved CPU-side into each instance's uvRect.
//

#include <metal_stdlib>
#include "MUICommon.h"
using namespace metal;

struct MUIImageVertexOut {
    float4 position [[position]];
    float2 localPosition;        // offset from quad center, layout units
    float2 uv;
    float2 halfSize [[flat]];
    float cornerRadius [[flat]];
    float opacity [[flat]];
};

static float mui_image_rounded_box_sdf(float2 p, float2 halfSize, float radius) {
    float2 q = abs(p) - halfSize + radius;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - radius;
}

vertex MUIImageVertexOut mui_image_vertex(
    uint vid [[vertex_id]],
    uint iid [[instance_id]],
    const device MUIImageInstance* instances [[buffer(0)]],
    constant MUIFrameUniforms& frame [[buffer(1)]]
) {
    // Unit quad corners (0..1), two triangles
    constexpr float2 corners[6] = {
        float2(0, 0), float2(1, 0), float2(1, 1),
        float2(1, 1), float2(0, 1), float2(0, 0)
    };

    MUIImageInstance inst = instances[iid];
    float2 corner = corners[vid];
    float2 local = (corner * 2.0 - 1.0) * inst.halfSize;
    float2 pos = inst.center + local;            // layout units, top-left origin, +Y down

    float2 pixel = pos * frame.pointScale;
    float2 ndc = float2(pixel.x / frame.viewportSize.x * 2.0 - 1.0,
                        1.0 - pixel.y / frame.viewportSize.y * 2.0);

    MUIImageVertexOut out;
    out.position = float4(ndc, 0.0, 1.0);
    out.localPosition = local;
    out.uv = inst.uvRect.xy + corner * inst.uvRect.zw;
    out.halfSize = inst.halfSize;
    out.cornerRadius = inst.cornerRadius;
    out.opacity = inst.opacity;
    return out;
}

fragment float4 mui_image_fragment(
    MUIImageVertexOut in [[stage_in]],
    texture2d<float> image [[texture(0)]],
    sampler imageSampler [[sampler(0)]]
) {
    float dist = mui_image_rounded_box_sdf(in.localPosition, in.halfSize, in.cornerRadius);
    if (dist > 0.0) {
        discard_fragment();
    }

    float4 color = image.sample(imageSampler, in.uv);

    // Anti-alias the rounded edge
    float aa = fwidth(dist);
    color.a *= (1.0 - smoothstep(-aa, 0.0, dist)) * in.opacity;
    return color;
}
