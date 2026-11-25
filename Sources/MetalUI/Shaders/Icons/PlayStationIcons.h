//
//  PlayStationIcons.h
//  MetalUI
//
//  SDF icon definitions for PlayStation-style controller buttons
//  Face buttons: Cross, Circle, Square, Triangle
//  Shoulder buttons: L1, L2, R1, R2
//

#ifndef PlayStationIcons_h
#define PlayStationIcons_h

#include "../SDFPrimitives.h"

// MARK: - Face Button Symbols
// Sized to match actual PlayStation controller proportions

/// Cross (X) symbol - two diagonal lines (reference size)
inline float sdfPSCross(float2 p, float size) {
    float arm = size * 0.32;
    float stroke = size * 0.09;
    
    // Diagonal top-left to bottom-right
    float d1 = sdfLine(p, float2(-arm, -arm), float2(arm, arm)) - stroke;
    // Diagonal top-right to bottom-left
    float d2 = sdfLine(p, float2(arm, -arm), float2(-arm, arm)) - stroke;
    
    return sdfUnion(d1, d2);
}

/// Circle symbol - ring shape (similar size to Cross)
inline float sdfPSCircle(float2 p, float size) {
    float radius = size * 0.38;
    float stroke = size * 0.07;
    
    return abs(sdfCircle(p, radius)) - stroke;
}

/// Square symbol - hollow square (similar size to Cross)
inline float sdfPSSquare(float2 p, float size) {
    float halfSize = size * 0.32;
    float stroke = size * 0.07;
    
    // Use line segments for consistent stroke width
    float top = sdfLine(p, float2(-halfSize, -halfSize), float2(halfSize, -halfSize)) - stroke;
    float right = sdfLine(p, float2(halfSize, -halfSize), float2(halfSize, halfSize)) - stroke;
    float bottom = sdfLine(p, float2(halfSize, halfSize), float2(-halfSize, halfSize)) - stroke;
    float left = sdfLine(p, float2(-halfSize, halfSize), float2(-halfSize, -halfSize)) - stroke;
    
    return sdfUnion(sdfUnion(top, right), sdfUnion(bottom, left));
}

/// Triangle symbol - hollow equilateral triangle pointing up (similar size to Cross)
inline float sdfPSTriangle(float2 p, float size) {
    float h = size * 0.40;
    float stroke = size * 0.07;
    
    // Triangle vertices (pointing up, centered vertically)
    // Shift down slightly so visual center matches other symbols
    float2 offset = float2(0, size * 0.05);
    float2 top = float2(0, -h) + offset;
    float2 bottomLeft = float2(-h * 0.866, h * 0.5) + offset;
    float2 bottomRight = float2(h * 0.866, h * 0.5) + offset;
    
    // Draw three lines
    float line1 = sdfLine(p, top, bottomRight) - stroke;
    float line2 = sdfLine(p, bottomRight, bottomLeft) - stroke;
    float line3 = sdfLine(p, bottomLeft, top) - stroke;
    
    return sdfUnion(sdfUnion(line1, line2), line3);
}

// MARK: - Shoulder Button Letters (shared with Xbox)

/// Letter L - vertical stem with bottom horizontal
inline float sdfPSL(float2 p, float size) {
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
inline float sdfPSR(float2 p, float size) {
    float h = size * 0.8;
    float w = size * 0.3;
    float stroke = size * 0.08;
    
    // Vertical stem on left
    float stem = sdfLine(p, float2(-w, -h * 0.5), float2(-w, h * 0.5)) - stroke;
    
    // Top bump using line segments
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

/// Digit 1
inline float sdfPSDigit1(float2 p, float size) {
    float h = size * 0.8;
    float stroke = size * 0.08;
    
    // Vertical stem
    float stem = sdfLine(p, float2(0, -h * 0.5), float2(0, h * 0.5)) - stroke;
    // Small top-left serif
    float serif = sdfLine(p, float2(-size * 0.12, -h * 0.35), float2(0, -h * 0.5)) - stroke;
    
    return sdfUnion(stem, serif);
}

/// Digit 2
inline float sdfPSDigit2(float2 p, float size) {
    float h = size * 0.8;
    float w = size * 0.28;
    float stroke = size * 0.08;
    
    // Top curve - smooth arc using multiple line segments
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

/// PlayStation bumper/trigger label (L1, L2, R1, R2)
/// labelIndex: 4=L1, 5=L2, 6=R1, 7=R2
inline float sdfPSBumperLabel(float2 p, float size, float labelIndex) {
    float spacing = size * 0.38;
    
    float letterDist;
    float digitDist;
    
    if (labelIndex < 5.5) {
        // L1 or L2
        letterDist = sdfPSL(p + float2(spacing, 0), size);
        if (labelIndex < 4.5) {
            digitDist = sdfPSDigit1(p - float2(spacing, 0), size);
        } else {
            digitDist = sdfPSDigit2(p - float2(spacing, 0), size);
        }
    } else {
        // R1 or R2
        letterDist = sdfPSR(p + float2(spacing, 0), size);
        if (labelIndex < 6.5) {
            digitDist = sdfPSDigit1(p - float2(spacing, 0), size);
        } else {
            digitDist = sdfPSDigit2(p - float2(spacing, 0), size);
        }
    }
    
    return sdfUnion(letterDist, digitDist);
}

/// PlayStation face button symbol
/// labelIndex: 0=Cross, 1=Circle, 2=Square, 3=Triangle
inline float sdfPSFaceButton(float2 p, float size, float labelIndex) {
    if (labelIndex < 0.5) {
        return sdfPSCross(p, size);
    } else if (labelIndex < 1.5) {
        return sdfPSCircle(p, size);
    } else if (labelIndex < 2.5) {
        return sdfPSSquare(p, size);
    } else {
        return sdfPSTriangle(p, size);
    }
}

#endif /* PlayStationIcons_h */
