//
//  MUIIndicator.metal
//  MetalUI
//
//  Instanced SDF selection indicator. One draw call renders every
//  indicator in the frame. Replaces the per-feature copies of
//  *SubCategoryIndicator.metal.
//

#include <metal_stdlib>
#include "MUICommon.h"
using namespace metal;

struct MUIIndicatorVertexOut {
    float4 position [[position]];
    float2 localPosition;        // offset from indicator center, layout units
    float2 halfSize [[flat]];
    float4 color [[flat]];
    float cornerRadius [[flat]];
};

static float mui_indicator_box_sdf(float2 p, float2 halfSize, float radius) {
    float2 q = abs(p) - halfSize + radius;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - radius;
}

vertex MUIIndicatorVertexOut mui_indicator_vertex(
    uint vid [[vertex_id]],
    uint iid [[instance_id]],
    const device MUIIndicatorInstance* instances [[buffer(0)]],
    constant MUIFrameUniforms& frame [[buffer(1)]]
) {
    constexpr float2 corners[6] = {
        float2(-1, -1), float2(1, -1), float2(1, 1),
        float2(1, 1), float2(-1, 1), float2(-1, -1)
    };

    MUIIndicatorInstance inst = instances[iid];
    float2 local = corners[vid] * inst.halfSize;
    float2 pos = inst.center + local;

    float2 pixel = pos * frame.pointScale;
    float2 ndc = float2(pixel.x / frame.viewportSize.x * 2.0 - 1.0,
                        1.0 - pixel.y / frame.viewportSize.y * 2.0);

    MUIIndicatorVertexOut out;
    out.position = float4(ndc, 0.0, 1.0);
    out.localPosition = local;
    out.halfSize = inst.halfSize;
    out.color = inst.color;
    out.cornerRadius = inst.cornerRadius;
    return out;
}

fragment float4 mui_indicator_fragment(MUIIndicatorVertexOut in [[stage_in]]) {
    float dist = mui_indicator_box_sdf(in.localPosition, in.halfSize, in.cornerRadius);

    if (dist > 0.0) {
        discard_fragment();
    }

    float aa = fwidth(dist);
    float alpha = 1.0 - smoothstep(-aa, 0.0, dist);

    float4 color = in.color;
    color.a *= alpha;
    return color;
}
