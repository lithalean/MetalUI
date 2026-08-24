//
//  MUIPanel.metal
//  MetalUI
//
//  Instanced SDF rounded-rect panel with optional border. One draw call
//  renders every panel in the frame. Replaces the per-feature copies of
//  window_* / menu_subwindow_* (WindowShader.metal, MenuSubWindow.metal and
//  the Build/Creation variants).
//

#include <metal_stdlib>
#include "MUICommon.h"
using namespace metal;

struct MUIPanelVertexOut {
    float4 position [[position]];
    float2 localPosition;        // offset from panel center, layout units
    float2 halfSize [[flat]];
    float4 fillColor [[flat]];
    float4 borderColor [[flat]];
    float cornerRadius [[flat]];
    float borderWidth [[flat]];
};

// Signed distance to a rounded rectangle (same formulation as the engine's
// WindowShader/MenuSubWindow shaders).
static float mui_rounded_box_sdf(float2 p, float2 halfSize, float radius) {
    float2 q = abs(p) - halfSize + radius;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - radius;
}

vertex MUIPanelVertexOut mui_panel_vertex(
    uint vid [[vertex_id]],
    uint iid [[instance_id]],
    const device MUIPanelInstance* instances [[buffer(0)]],
    constant MUIFrameUniforms& frame [[buffer(1)]]
) {
    // Unit quad corners (-1..1), two triangles
    constexpr float2 corners[6] = {
        float2(-1, -1), float2(1, -1), float2(1, 1),
        float2(1, 1), float2(-1, 1), float2(-1, -1)
    };

    MUIPanelInstance inst = instances[iid];
    float2 local = corners[vid] * inst.halfSize;
    float2 pos = inst.center + local;            // layout units, top-left origin, +Y down

    float2 pixel = pos * frame.pointScale;
    float2 ndc = float2(pixel.x / frame.viewportSize.x * 2.0 - 1.0,
                        1.0 - pixel.y / frame.viewportSize.y * 2.0);

    MUIPanelVertexOut out;
    out.position = float4(ndc, 0.0, 1.0);
    out.localPosition = local;
    out.halfSize = inst.halfSize;
    out.fillColor = inst.fillColor;
    out.borderColor = inst.borderColor;
    out.cornerRadius = inst.cornerRadius;
    out.borderWidth = inst.borderWidth;
    return out;
}

fragment float4 mui_panel_fragment(MUIPanelVertexOut in [[stage_in]]) {
    float dist = mui_rounded_box_sdf(in.localPosition, in.halfSize, in.cornerRadius);

    // Outside the shape entirely
    if (dist > 0.0) {
        discard_fragment();
    }

    // Border region hugs the inside of the shape edge (legacy
    // menu_subwindow_fragment behavior); borderWidth 0 = no border.
    float4 color = (in.borderWidth > 0.0 && dist > -in.borderWidth)
        ? in.borderColor
        : in.fillColor;

    // Anti-alias the outer edge
    float aa = fwidth(dist);
    float alpha = 1.0 - smoothstep(-aa, 0.0, dist);
    color.a *= alpha;

    return color;
}
