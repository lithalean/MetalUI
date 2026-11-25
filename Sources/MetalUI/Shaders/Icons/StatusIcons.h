//
//  StatusIcons.h
//  MetalUI
//
//  SDF icon definitions for status/state overlays layered on top of other
//  icons. Shared by CreationModule (locked classes/races) and ActionModule
//  (locked build options) — features cannot import each other, so shared
//  overlay icons live in the engine metallib alongside ClassIcons.h.
//
//  Icons: Unavailable (prohibition sign — ring + diagonal slash)
//

#ifndef StatusIcons_h
#define StatusIcons_h

#include <metal_stdlib>
using namespace metal;

// Include SDF primitives from Engine
#include "../SDFPrimitives.h"

// ============================================================================
// MARK: - Unavailable Icon (Prohibition Sign)
// ============================================================================

/// Prohibition sign: a thick ring crossed by a diagonal slash running from the
/// top-left to the bottom-right. Designed as an OVERLAY drawn on top of a
/// planned-but-locked selection (e.g. an unimplemented class or race). The
/// slash is clipped to the ring so it never pokes past the circle.
///
/// @param p    Point to evaluate (icon-local space)
/// @param size Icon scale (matches the ClassIcons.h convention)
inline float sdfUnavailableIcon(float2 p, float size) {
    p = p / size;

    // Ring: outer radius ~0.475, inner radius ~0.325 (stroke 0.075).
    float ring = abs(sdfCircle(p, 0.40)) - 0.075;

    // Diagonal slash, top-left → bottom-right. Endpoints sit on the ring
    // centre-line (radius 0.40) so the bar visually merges into the ring.
    float slash = sdfSegment(p, float2(-0.283, 0.283), float2(0.283, -0.283)) - 0.075;

    // Clip the slash to the outer edge of the ring so its rounded caps stay
    // inside the circle.
    slash = sdfIntersect(slash, sdfCircle(p, 0.475));

    return sdfUnion(ring, slash) * size;
}

#endif /* StatusIcons_h */
