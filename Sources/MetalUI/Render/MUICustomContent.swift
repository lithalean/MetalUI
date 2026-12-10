//
//  MUICustomContent.swift
//  MetalUI
//
//  The feature-content escape hatch: a widget whose closure encodes
//  feature-owned Metal drawing (icon grids, SDF glyph shaders, class cards)
//  into MetalUI's single render pass, at the custom slot in the batch order
//  (after panels, before indicators and text). This is the seam that keeps
//  "MetalUI owns the frame, the feature owns the cell content" (design doc
//  §8/§13) working for content that is itself Metal-drawn.
//
//  The closure may change encoder state freely — MetalUI re-sets its own
//  pipeline for each following batch.
//

import Metal

public struct MUICustomDrawInfo {
    public let encoder: MTLRenderCommandEncoder
    /// The renderer's device — use this to lazily create feature pipelines;
    /// do NOT call encoder.device (some AGX encoder proxies don't respond
    /// to it, e.g. under Xcode preview JIT).
    public let device: MTLDevice
    /// Drawable size in layout units (same space as everything else).
    public let viewportSize: MUISize
    /// Render target format and sample count — custom pipelines must match
    /// them to be encodable on `encoder`.
    public let pixelFormat: MTLPixelFormat
    public let sampleCount: Int
    /// Pixels per layout unit (the renderer's `contentScale`).
    public let contentScale: Float
}

public struct MUICustomContent: MUIWidget {
    public let id: MUIID
    private let encode: (MUICustomDrawInfo) -> Void

    public init(id: MUIID, encode: @escaping (MUICustomDrawInfo) -> Void) {
        self.id = id
        self.encode = encode
    }

    public func emit(into list: inout MUIDrawList, context: MUIContext) {
        list.addCustom(MUICustomCmd(id: id, payload: MUIEncodeHook(encode: encode)))
    }
}

/// The renderer-side payload behind MUICustomCmd's opaque `Any`.
struct MUIEncodeHook {
    let encode: (MUICustomDrawInfo) -> Void
}
