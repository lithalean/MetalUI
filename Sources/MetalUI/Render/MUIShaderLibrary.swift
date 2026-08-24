//
//  MUIShaderLibrary.swift
//  MetalUI
//
//  Loads the package's compiled shaders. The .metal sources in Shaders/
//  compile into default.metallib inside Bundle.module automatically — same
//  convention as MercuryShaderLibrary and the feature shader libraries.
//  Both Xcode and current SwiftPM (`swift build`, full Xcode toolchain
//  selected) compile them; if the metallib is ever missing, make() returns
//  nil and the renderer no-ops (Core stays usable/testable without the GPU).
//

import Metal
import Foundation

public enum MUIShaderLibrary {
    public static func make(_ device: MTLDevice) -> MTLLibrary? {
        #if SWIFT_PACKAGE
        return try? device.makeDefaultLibrary(bundle: .module)
        #else
        return device.makeDefaultLibrary()
        #endif
    }
}
