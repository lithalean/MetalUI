//
//  MUIImageLibrary.swift
//  MetalUI
//
//  Host-owned image store behind MUIImageRef. Hosts decode artwork however
//  they like (off the main thread), then hand the CGImage over with
//  `set(_:for:)`; the renderer uploads it to an MTLTexture lazily on first
//  draw and caches it. Scenes reference images by ref only, so Core stays
//  Metal/CoreGraphics-free.
//
//  Missing refs are simply skipped at draw time — hosts draw their own
//  placeholder (a panel) under the image and it shows until the pixels
//  arrive.
//

import CoreGraphics
import Metal
import MetalKit

public final class MUIImageLibrary {

    private struct Entry {
        let image: CGImage
        var texture: MTLTexture?
    }

    private var entries: [MUIImageRef: Entry] = [:]

    public init() {}

    /// Registers (or replaces) the pixels for `ref`.
    public func set(_ image: CGImage, for ref: MUIImageRef) {
        entries[ref] = Entry(image: image, texture: nil)
    }

    public func remove(_ ref: MUIImageRef) {
        entries[ref] = nil
    }

    public func removeAll() {
        entries.removeAll()
    }

    public func contains(_ ref: MUIImageRef) -> Bool {
        entries[ref] != nil
    }

    /// Pixel size of a registered image (aspect-fill math).
    public func size(of ref: MUIImageRef) -> MUISize? {
        guard let image = entries[ref]?.image else { return nil }
        return MUISize(width: Float(image.width), height: Float(image.height))
    }

    // MARK: - Renderer side

    /// The GPU texture for `ref`, uploading on first use. Mipmapped so
    /// posters stay smooth when drawn well below their decoded size.
    func texture(for ref: MUIImageRef, loader: MTKTextureLoader) -> MTLTexture? {
        guard var entry = entries[ref] else { return nil }
        if let texture = entry.texture { return texture }

        let options: [MTKTextureLoader.Option: Any] = [
            // The MetalUI drawable is bgra8Unorm (non-sRGB) and panel colors
            // are authored as raw values, so pass pixels through untouched.
            .SRGB: false,
            .generateMipmaps: true,
            .textureUsage: MTLTextureUsage.shaderRead.rawValue,
            .textureStorageMode: MTLStorageMode.private.rawValue
        ]
        guard let texture = try? loader.newTexture(cgImage: entry.image, options: options) else {
            return nil
        }
        texture.label = "MetalUI.image(\(ref.raw))"
        entry.texture = texture
        entries[ref] = entry
        return texture
    }
}
