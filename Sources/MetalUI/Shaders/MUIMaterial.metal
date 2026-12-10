//
//  MUIMaterial.metal
//  MetalUI
//
//  Glass panes (MUIMaterialCmd). The renderer draws a frame with glass into
//  an offscreen target; at each pane it blurs what's been drawn so far
//  (quarter resolution, MPS Gaussian) and draws the pane here, sampling
//  that blur inside an SDF rounded rect:
//    • saturation boost and tint over the blurred backdrop
//    • lens bend: near the edges the backdrop is sampled further toward the
//      pane's center, so content bends into the edge like thick glass
//    • specular rim: a bright inner edge, strongest along the top (light
//      from above), plus a faint top-to-bottom sheen
//  `mui_composite_*` copies the finished offscreen frame to the drawable.
//

#include <metal_stdlib>
#include "MUICommon.h"
using namespace metal;

struct MUIMaterialVertexOut {
    float4 position [[position]];
    float2 localPosition;        // offset from pane center, layout units
    float2 halfSize [[flat]];
    float4 tint [[flat]];
    float cornerRadius [[flat]];
    float saturation [[flat]];
    float rim [[flat]];
    float refraction [[flat]];
};

static float mui_material_box_sdf(float2 p, float2 halfSize, float radius) {
    float2 q = abs(p) - halfSize + radius;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - radius;
}

vertex MUIMaterialVertexOut mui_material_vertex(
    uint vid [[vertex_id]],
    uint iid [[instance_id]],
    const device MUIMaterialInstance* instances [[buffer(0)]],
    constant MUIFrameUniforms& frame [[buffer(1)]]
) {
    constexpr float2 corners[6] = {
        float2(-1, -1), float2(1, -1), float2(1, 1),
        float2(1, 1), float2(-1, 1), float2(-1, -1)
    };

    MUIMaterialInstance inst = instances[iid];
    float2 local = corners[vid] * inst.halfSize;
    float2 pixel = (inst.center + local) * frame.pointScale;

    MUIMaterialVertexOut out;
    out.position = float4(pixel.x / frame.viewportSize.x * 2.0 - 1.0,
                          1.0 - pixel.y / frame.viewportSize.y * 2.0, 0.0, 1.0);
    out.localPosition = local;
    out.halfSize = inst.halfSize;
    out.tint = inst.tint;
    out.cornerRadius = min(inst.cornerRadius, min(inst.halfSize.x, inst.halfSize.y));
    out.saturation = inst.saturation;
    out.rim = inst.rim;
    out.refraction = inst.refraction;
    return out;
}

fragment float4 mui_material_fragment(
    MUIMaterialVertexOut in [[stage_in]],
    constant MUIFrameUniforms& frame [[buffer(1)]],
    texture2d<float> backdrop [[texture(0)]],
    sampler backdropSampler [[sampler(0)]]
) {
    float dist = mui_material_box_sdf(in.localPosition, in.halfSize, in.cornerRadius);
    if (dist > 0.0) {
        discard_fragment();
    }
    float aa = fwidth(dist);
    float coverage = 1.0 - smoothstep(-aa, 0.0, dist);

    // Edge band: 1 at the edge, 0 a band's width inside
    float band = max(min(in.cornerRadius, 22.0), 6.0);
    float edge = 1.0 - smoothstep(0.0, band, -dist);

    // Lens bend: sample toward the center near the edge
    float2 toCenter = -in.localPosition / max(in.halfSize, float2(1.0));
    float2 bendPixels = toCenter * edge * edge * in.refraction * frame.pointScale;
    float2 uv = (in.position.xy + bendPixels) / frame.viewportSize;
    float3 color = backdrop.sample(backdropSampler, uv).rgb;

    // Vivid backdrop, then the tint
    float luma = dot(color, float3(0.2126, 0.7152, 0.0722));
    color = mix(float3(luma), color, in.saturation);
    color = mix(color, in.tint.rgb, in.tint.a);

    // Sheen (top brighter) + specular rim (strongest at the top edge)
    float vertical = clamp(in.localPosition.y / max(in.halfSize.y, 1.0), -1.0, 1.0);   // -1 top … 1 bottom
    color += 0.035 * in.rim * (1.0 - (vertical * 0.5 + 0.5));
    float rimLine = 1.0 - smoothstep(0.0, 1.5 + aa, -dist);   // ~1.5 layout units
    float light = mix(0.35, 1.0, clamp(-vertical * 0.5 + 0.5, 0.0, 1.0));
    color += in.rim * (0.55 * rimLine * light + 0.08 * edge * light);

    return float4(min(color, float3(1.0)), coverage);
}

// MARK: - Composite (offscreen frame → drawable)

struct MUICompositeVertexOut {
    float4 position [[position]];
    float2 uv;
};

vertex MUICompositeVertexOut mui_composite_vertex(uint vid [[vertex_id]]) {
    constexpr float2 corners[6] = {
        float2(0, 0), float2(1, 0), float2(1, 1),
        float2(1, 1), float2(0, 1), float2(0, 0)
    };
    float2 corner = corners[vid];
    MUICompositeVertexOut out;
    out.position = float4(corner.x * 2.0 - 1.0, 1.0 - corner.y * 2.0, 0.0, 1.0);
    out.uv = corner;
    return out;
}

fragment float4 mui_composite_fragment(
    MUICompositeVertexOut in [[stage_in]],
    texture2d<float> frameTexture [[texture(0)]],
    sampler frameSampler [[sampler(0)]]
) {
    return frameTexture.sample(frameSampler, in.uv);
}
