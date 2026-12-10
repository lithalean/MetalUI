//
//  MUIColorSpace.swift
//  MetalUI
//
//  MetalUI writes sRGB-encoded colors into .bgra8Unorm targets. Tagging the
//  output as sRGB lets the system color-match it to the display. Untagged
//  (nil), the values pass straight through to a wide-gamut (Display P3)
//  panel and every color comes out oversaturated.
//

import MetalKit

enum MUIColorSpace {
    static let output = CGColorSpace(name: CGColorSpace.sRGB)
}

extension MTKView {
    func applyMUIOutputColorSpace() {
        #if os(macOS)
        colorspace = MUIColorSpace.output
        #else
        (layer as? CAMetalLayer)?.colorspace = MUIColorSpace.output
        #endif
    }
}
