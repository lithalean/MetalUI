//
//  MUIPipelineCache.swift
//  MetalUI
//
//  Builds and caches the render pipeline states by primitive kind. Blending
//  matches the legacy menu renderers exactly (sourceAlpha /
//  oneMinusSourceAlpha on both RGB and alpha, per
//  MenuWindowRenderer.buildPipeline).
//

import Metal

final class MUIPipelineCache {

    enum Kind: Hashable {
        case panel
        case text
        case indicator
        case image
        /// Glass panes (blending on; they're opaque inside, AA at the edge)
        case material
        /// Offscreen frame → drawable copy (blending off)
        case composite
    }

    private let device: MTLDevice
    private let library: MTLLibrary
    private var states: [Key: MTLRenderPipelineState] = [:]

    private struct Key: Hashable {
        let kind: Kind
        let pixelFormat: MTLPixelFormat
        let sampleCount: Int
    }

    init(device: MTLDevice, library: MTLLibrary) {
        self.device = device
        self.library = library
    }

    func pipeline(for kind: Kind, pixelFormat: MTLPixelFormat, sampleCount: Int = 1) -> MTLRenderPipelineState? {
        let key = Key(kind: kind, pixelFormat: pixelFormat, sampleCount: sampleCount)
        if let cached = states[key] { return cached }

        let vertexName: String
        let fragmentName: String
        switch kind {
        case .panel:
            vertexName = "mui_panel_vertex"
            fragmentName = "mui_panel_fragment"
        case .text:
            vertexName = "mui_text_vertex"
            fragmentName = "mui_text_fragment"
        case .indicator:
            vertexName = "mui_indicator_vertex"
            fragmentName = "mui_indicator_fragment"
        case .image:
            vertexName = "mui_image_vertex"
            fragmentName = "mui_image_fragment"
        case .material:
            vertexName = "mui_material_vertex"
            fragmentName = "mui_material_fragment"
        case .composite:
            vertexName = "mui_composite_vertex"
            fragmentName = "mui_composite_fragment"
        }

        guard let vertexFunc = library.makeFunction(name: vertexName),
              let fragmentFunc = library.makeFunction(name: fragmentName) else {
            return nil
        }

        let desc = MTLRenderPipelineDescriptor()
        desc.label = "MetalUI.\(kind)"
        desc.vertexFunction = vertexFunc
        desc.fragmentFunction = fragmentFunc
        desc.rasterSampleCount = sampleCount
        desc.colorAttachments[0].pixelFormat = pixelFormat
        desc.colorAttachments[0].isBlendingEnabled = kind != .composite
        desc.colorAttachments[0].sourceRGBBlendFactor = .sourceAlpha
        desc.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
        desc.colorAttachments[0].sourceAlphaBlendFactor = .sourceAlpha
        desc.colorAttachments[0].destinationAlphaBlendFactor = .oneMinusSourceAlpha

        let state = try? device.makeRenderPipelineState(descriptor: desc)
        states[key] = state
        return state
    }
}
