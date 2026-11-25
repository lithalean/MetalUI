//
//  XboxIcons.h
//  MetalUI
//
//  SDF icon definitions for Xbox-style controller buttons
//  Face buttons: A, B, X, Y
//  Shoulder buttons: LB, LT, RB, RT (L1, L2, R1, R2)
//

#ifndef XboxIcons_h
#define XboxIcons_h

#include "../SDFPrimitives.h"

// MARK: - Face Button Letters

/// Letter A - clean triangular design with crossbar
inline float sdfXboxA(float2 p, float size) {
    float h = size * 0.8;   // Total height
    float w = size * 0.35;  // Half-width at base
    float stroke = size * 0.08;
    
    // Left leg
    float left = sdfLine(p, float2(-w, h * 0.5), float2(0, -h * 0.5)) - stroke;
    // Right leg
    float right = sdfLine(p, float2(w, h * 0.5), float2(0, -h * 0.5)) - stroke;
    // Crossbar (positioned at 1/3 from bottom)
    float crossY = h * 0.15;
    float crossW = w * 0.55;
    float cross = sdfLine(p, float2(-crossW, crossY), float2(crossW, crossY)) - stroke;
    
    return sdfUnion(sdfUnion(left, right), cross);
}

/// Letter B - vertical stem with two curved bumps
inline float sdfXboxB(float2 p, float size) {
    float h = size * 0.8;
    float w = size * 0.3;
    float stroke = size * 0.08;
    
    // Vertical stem on left
    float stem = sdfLine(p, float2(-w, -h * 0.5), float2(-w, h * 0.5)) - stroke;
    
    // Top bump - use lines to form a curve: top horizontal, right curve down, back to middle
    float bumpW = w * 0.85;
    
    // Top section
    float topH = sdfLine(p, float2(-w, -h * 0.5), float2(bumpW * 0.3, -h * 0.5)) - stroke;
    float topCurve1 = sdfLine(p, float2(bumpW * 0.3, -h * 0.5), float2(bumpW, -h * 0.35)) - stroke;
    float topCurve2 = sdfLine(p, float2(bumpW, -h * 0.35), float2(bumpW, -h * 0.15)) - stroke;
    float topCurve3 = sdfLine(p, float2(bumpW, -h * 0.15), float2(bumpW * 0.3, 0)) - stroke;
    float midH = sdfLine(p, float2(-w, 0), float2(bumpW * 0.3, 0)) - stroke;
    
    // Bottom section
    float botCurve1 = sdfLine(p, float2(bumpW * 0.3, 0), float2(bumpW, h * 0.15)) - stroke;
    float botCurve2 = sdfLine(p, float2(bumpW, h * 0.15), float2(bumpW, h * 0.35)) - stroke;
    float botCurve3 = sdfLine(p, float2(bumpW, h * 0.35), float2(bumpW * 0.3, h * 0.5)) - stroke;
    float botH = sdfLine(p, float2(-w, h * 0.5), float2(bumpW * 0.3, h * 0.5)) - stroke;
    
    float topBump = sdfUnion(sdfUnion(topH, topCurve1), sdfUnion(topCurve2, topCurve3));
    float botBump = sdfUnion(sdfUnion(botCurve1, botCurve2), sdfUnion(botCurve3, botH));
    
    return sdfUnion(sdfUnion(stem, midH), sdfUnion(topBump, botBump));
}

/// Letter X - two diagonal strokes crossing
inline float sdfXboxX(float2 p, float size) {
    float h = size * 0.8;
    float w = size * 0.35;
    float stroke = size * 0.08;
    
    // Diagonal top-left to bottom-right
    float d1 = sdfLine(p, float2(-w, -h * 0.5), float2(w, h * 0.5)) - stroke;
    // Diagonal top-right to bottom-left
    float d2 = sdfLine(p, float2(w, -h * 0.5), float2(-w, h * 0.5)) - stroke;
    
    return sdfUnion(d1, d2);
}

/// Letter Y - two diagonals meeting at center, stem going down
inline float sdfXboxY(float2 p, float size) {
    float h = size * 0.8;
    float w = size * 0.35;
    float stroke = size * 0.08;
    
    // Left diagonal to center
    float left = sdfLine(p, float2(-w, -h * 0.5), float2(0, 0)) - stroke;
    // Right diagonal to center
    float right = sdfLine(p, float2(w, -h * 0.5), float2(0, 0)) - stroke;
    // Vertical stem from center down
    float stem = sdfLine(p, float2(0, 0), float2(0, h * 0.5)) - stroke;
    
    return sdfUnion(sdfUnion(left, right), stem);
}

// MARK: - Shoulder Button Letters

/// Letter L - vertical stem with bottom horizontal
inline float sdfXboxL(float2 p, float size) {
    float h = size * 0.8;
    float w = size * 0.28;
    float stroke = size * 0.08;
    
    // Vertical stem
    float stem = sdfLine(p, float2(-w, -h * 0.5), float2(-w, h * 0.5)) - stroke;
    // Bottom horizontal
    float bottom = sdfLine(p, float2(-w, h * 0.5), float2(w, h * 0.5)) - stroke;
    
    return sdfUnion(stem, bottom);
}

/// Letter R - vertical stem with top bump and diagonal leg
inline float sdfXboxR(float2 p, float size) {
    float h = size * 0.8;
    float w = size * 0.3;
    float stroke = size * 0.08;
    
    // Vertical stem on left
    float stem = sdfLine(p, float2(-w, -h * 0.5), float2(-w, h * 0.5)) - stroke;
    
    // Top bump using line segments (like B but only top half)
    float bumpW = w * 0.85;
    
    // Top horizontal
    float topH = sdfLine(p, float2(-w, -h * 0.5), float2(bumpW * 0.3, -h * 0.5)) - stroke;
    // Curve segments
    float curve1 = sdfLine(p, float2(bumpW * 0.3, -h * 0.5), float2(bumpW, -h * 0.35)) - stroke;
    float curve2 = sdfLine(p, float2(bumpW, -h * 0.35), float2(bumpW, -h * 0.15)) - stroke;
    float curve3 = sdfLine(p, float2(bumpW, -h * 0.15), float2(bumpW * 0.3, 0)) - stroke;
    // Middle horizontal (to connect to leg)
    float midH = sdfLine(p, float2(-w, 0), float2(bumpW * 0.3, 0)) - stroke;
    
    // Diagonal leg from middle-right to bottom-right
    float leg = sdfLine(p, float2(0, 0), float2(w, h * 0.5)) - stroke;
    
    float bump = sdfUnion(sdfUnion(topH, curve1), sdfUnion(curve2, curve3));
    
    return sdfUnion(sdfUnion(stem, midH), sdfUnion(bump, leg));
}

// MARK: - Digit Glyphs

/// Digit 1
inline float sdfXboxDigit1(float2 p, float size) {
    float h = size * 0.8;
    float stroke = size * 0.08;
    
    // Vertical stem
    float stem = sdfLine(p, float2(0, -h * 0.5), float2(0, h * 0.5)) - stroke;
    // Small top-left serif
    float serif = sdfLine(p, float2(-size * 0.12, -h * 0.35), float2(0, -h * 0.5)) - stroke;
    
    return sdfUnion(stem, serif);
}

/// Digit 2
inline float sdfXboxDigit2(float2 p, float size) {
    float h = size * 0.8;
    float w = size * 0.28;
    float stroke = size * 0.08;
    
    // Top curve - smooth arc using multiple line segments
    // Start from left, curve up and over to right
    float c1 = sdfLine(p, float2(-w * 0.6, -h * 0.2), float2(-w * 0.3, -h * 0.4)) - stroke;
    float c2 = sdfLine(p, float2(-w * 0.3, -h * 0.4), float2(0, -h * 0.5)) - stroke;
    float c3 = sdfLine(p, float2(0, -h * 0.5), float2(w * 0.5, -h * 0.45)) - stroke;
    float c4 = sdfLine(p, float2(w * 0.5, -h * 0.45), float2(w, -h * 0.3)) - stroke;
    float c5 = sdfLine(p, float2(w, -h * 0.3), float2(w, -h * 0.1)) - stroke;
    
    // Diagonal from arc to bottom-left
    float diag = sdfLine(p, float2(w, -h * 0.1), float2(-w, h * 0.5)) - stroke;
    
    // Bottom horizontal
    float bottom = sdfLine(p, float2(-w, h * 0.5), float2(w, h * 0.5)) - stroke;
    
    float curve = sdfUnion(sdfUnion(c1, c2), sdfUnion(c3, c4));
    curve = sdfUnion(curve, c5);
    
    return sdfUnion(sdfUnion(curve, diag), bottom);
}

// MARK: - Combined Labels

/// Xbox bumper/trigger label (L1, L2, R1, R2)
/// labelIndex: 4=L1, 5=L2, 6=R1, 7=R2
inline float sdfXboxBumperLabel(float2 p, float size, float labelIndex) {
    float spacing = size * 0.38;
    
    float letterDist;
    float digitDist;
    
    if (labelIndex < 5.5) {
        // L1 or L2
        letterDist = sdfXboxL(p + float2(spacing, 0), size);
        if (labelIndex < 4.5) {
            digitDist = sdfXboxDigit1(p - float2(spacing, 0), size);
        } else {
            digitDist = sdfXboxDigit2(p - float2(spacing, 0), size);
        }
    } else {
        // R1 or R2
        letterDist = sdfXboxR(p + float2(spacing, 0), size);
        if (labelIndex < 6.5) {
            digitDist = sdfXboxDigit1(p - float2(spacing, 0), size);
        } else {
            digitDist = sdfXboxDigit2(p - float2(spacing, 0), size);
        }
    }
    
    return sdfUnion(letterDist, digitDist);
}

/// Xbox face button label
/// labelIndex: 0=A, 1=B, 2=X, 3=Y
inline float sdfXboxFaceButton(float2 p, float size, float labelIndex) {
    if (labelIndex < 0.5) {
        return sdfXboxA(p, size);
    } else if (labelIndex < 1.5) {
        return sdfXboxB(p, size);
    } else if (labelIndex < 2.5) {
        return sdfXboxX(p, size);
    } else {
        return sdfXboxY(p, size);
    }
}

#endif /* XboxIcons_h */
