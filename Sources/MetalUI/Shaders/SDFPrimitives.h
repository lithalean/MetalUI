//
//  SDFPrimitives.h
//  MetalUI
//
//  Shared SDF primitive functions for icon rendering
//  Include this header in any Metal shader that needs SDF primitives
//

#ifndef SDFPrimitives_h
#define SDFPrimitives_h

#include <metal_stdlib>
using namespace metal;

// MARK: - Basic SDF Primitives

/// Circle SDF
/// @param p Point to evaluate
/// @param r Radius
inline float sdfCircle(float2 p, float r) {
    return length(p) - r;
}

/// Box SDF (axis-aligned)
/// @param p Point to evaluate
/// @param b Half-extents (width/2, height/2)
inline float sdfBox(float2 p, float2 b) {
    float2 d = abs(p) - b;
    return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0);
}

/// Rounded box SDF
/// @param p Point to evaluate
/// @param b Half-extents
/// @param r Corner radius
inline float sdfRoundedBox(float2 p, float2 b, float r) {
    float2 q = abs(p) - b + r;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

/// Triangle SDF
/// @param p Point to evaluate
/// @param p0, p1, p2 Triangle vertices
inline float sdfTriangle(float2 p, float2 p0, float2 p1, float2 p2) {
    float2 e0 = p1 - p0, e1 = p2 - p1, e2 = p0 - p2;
    float2 v0 = p - p0, v1 = p - p1, v2 = p - p2;
    float2 pq0 = v0 - e0 * clamp(dot(v0, e0) / dot(e0, e0), 0.0, 1.0);
    float2 pq1 = v1 - e1 * clamp(dot(v1, e1) / dot(e1, e1), 0.0, 1.0);
    float2 pq2 = v2 - e2 * clamp(dot(v2, e2) / dot(e2, e2), 0.0, 1.0);
    float s = sign(e0.x * e2.y - e0.y * e2.x);
    float2 d = min(min(float2(dot(pq0, pq0), s * (v0.x * e0.y - v0.y * e0.x)),
                       float2(dot(pq1, pq1), s * (v1.x * e1.y - v1.y * e1.x))),
                       float2(dot(pq2, pq2), s * (v2.x * e2.y - v2.y * e2.x)));
    return -sqrt(d.x) * sign(d.y);
}

/// Line segment SDF (distance to line, not capsule)
/// @param p Point to evaluate
/// @param a Line start
/// @param b Line end
inline float sdfLine(float2 p, float2 a, float2 b) {
    float2 pa = p - a, ba = b - a;
    float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
    return length(pa - ba * h);
}

/// Capsule/segment SDF (line with thickness)
/// @param p Point to evaluate
/// @param a Segment start
/// @param b Segment end
/// Returns distance to the line - subtract thickness to get capsule
inline float sdfSegment(float2 p, float2 a, float2 b) {
    float2 pa = p - a, ba = b - a;
    float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
    return length(pa - ba * h);
}

/// 5-pointed star SDF
/// @param p Point to evaluate
/// @param r Outer radius
/// @param rf Inner radius factor (0-1)
inline float sdfStar5(float2 p, float r, float rf) {
    const float2 k1 = float2(0.809016994375, -0.587785252292);
    const float2 k2 = float2(-k1.x, k1.y);
    p.x = abs(p.x);
    p -= 2.0 * max(dot(k1, p), 0.0) * k1;
    p -= 2.0 * max(dot(k2, p), 0.0) * k2;
    p.x = abs(p.x);
    p.y -= r;
    float2 ba = rf * float2(-k1.y, k1.x) - float2(0, 1);
    float h = clamp(dot(p, ba) / dot(ba, ba), 0.0, r);
    return length(p - ba * h) * sign(p.y * ba.x - p.x * ba.y);
}

/// Ellipse SDF (approximate)
/// @param p Point to evaluate
/// @param ab Half-extents (width/2, height/2)
inline float sdfEllipse(float2 p, float2 ab) {
    // Near-equal axes make l = ab.y^2 - ab.x^2 ≈ 0 → division by zero → NaN
    // (which floods filled icons white). Fall back to a circle in that case.
    if (abs(ab.x - ab.y) < 1e-4) { return length(p) - min(ab.x, ab.y); }
    p = abs(p);
    if (p.x > p.y) { p = p.yx; ab = ab.yx; }
    float l = ab.y * ab.y - ab.x * ab.x;
    float m = ab.x * p.x / l;
    float n = ab.y * p.y / l;
    float m2 = m * m;
    float n2 = n * n;
    float c = (m2 + n2 - 1.0) / 3.0;
    float c3 = c * c * c;
    float q = c3 + m2 * n2 * 2.0;
    float d = c3 + m2 * n2;
    float g = m + m * n2;
    float co;
    if (d < 0.0) {
        float h = acos(q / c3) / 3.0;
        float s = cos(h);
        float t = sin(h) * sqrt(3.0);
        float rx = sqrt(-c * (s + t + 2.0) + m2);
        float ry = sqrt(-c * (s - t + 2.0) + m2);
        co = (ry + sign(l) * rx + abs(g) / (rx * ry) - m) / 2.0;
    } else {
        float h = 2.0 * m * n * sqrt(d);
        float s = sign(q + h) * pow(abs(q + h), 1.0 / 3.0);
        float u = sign(q - h) * pow(abs(q - h), 1.0 / 3.0);
        float rx = -s - u - c * 4.0 + 2.0 * m2;
        float ry = (s - u) * sqrt(3.0);
        float rm = sqrt(rx * rx + ry * ry);
        co = (ry / sqrt(rm - rx) + 2.0 * g / rm - m) / 2.0;
    }
    float2 r = ab * float2(co, sqrt(1.0 - co * co));
    return length(r - p) * sign(p.y - r.y);
}

/// Arc SDF
/// @param p Point to evaluate
/// @param sc sin/cos of arc angle
/// @param ra Radius
/// @param rb Thickness
inline float sdfArc(float2 p, float2 sc, float ra, float rb) {
    p.x = abs(p.x);
    return ((sc.y * p.x > sc.x * p.y) ? length(p - sc * ra) : abs(length(p) - ra)) - rb;
}

// MARK: - SDF Operations

/// Union of two SDFs (combines shapes)
inline float sdfUnion(float a, float b) {
    return min(a, b);
}

/// Subtraction of two SDFs (cuts b from a)
inline float sdfSubtract(float a, float b) {
    return max(a, -b);
}

/// Alias for sdfSubtract
inline float sdfSubtraction(float a, float b) {
    return max(a, -b);
}

/// Intersection of two SDFs (keeps overlap)
inline float sdfIntersect(float a, float b) {
    return max(a, b);
}

/// Smooth union of two SDFs
inline float sdfSmoothUnion(float a, float b, float k) {
    float h = clamp(0.5 + 0.5 * (b - a) / k, 0.0, 1.0);
    return mix(b, a, h) - k * h * (1.0 - h);
}

// MARK: - DuoTone Composition

/// Fills two SDF regions into one straight-alpha color, FontAwesome-DuoTone
/// style: the SECONDARY shape underneath at reduced opacity, the PRIMARY shape
/// on top at full opacity. Both regions are filled (interior where dist < 0),
/// so a duotone icon reads as a solid two-tone glyph rather than an outline.
///
/// @param dPrimary        SDF of the hero/foreground region (full opacity)
/// @param dSecondary      SDF of the supporting/fill region (reduced opacity)
/// @param primaryColor    RGB for the primary region
/// @param secondaryColor  RGB for the secondary region (usually == primary)
/// @param secondaryOpacity Secondary layer opacity (~0.4 for the FA look)
inline float4 duotoneComposite(float dPrimary, float dSecondary,
                               float3 primaryColor, float3 secondaryColor,
                               float secondaryOpacity) {
    float ap = 1.0 - smoothstep(0.0, max(fwidth(dPrimary),   1e-4), dPrimary);
    float as = 1.0 - smoothstep(0.0, max(fwidth(dSecondary), 1e-4), dSecondary);
    float4 c = float4(secondaryColor, as * secondaryOpacity);  // secondary underneath
    c.rgb = mix(c.rgb, primaryColor, ap);                       // primary on top
    c.a   = max(c.a, ap);
    return c;
}

#endif /* SDFPrimitives_h */
