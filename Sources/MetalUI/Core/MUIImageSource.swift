//
//  MUIImageSource.swift
//  MetalUI
//
//  Where an image's pixels come from. Core stays Metal-free: a source is a
//  stable cache key plus a CGImage loader. The renderer's texture cache
//  (Render/MUITextureCache) loads each key once — off the main thread for
//  files, synchronously for already-decoded images — and keeps the texture
//  while it's being drawn.
//

import CoreGraphics
import Foundation
import ImageIO

nonisolated public struct MUIImageSource: Hashable, Sendable {
    /// Identifies the pixels; two sources with the same key share a texture.
    public let key: String
    /// True for already-decoded images: the renderer uploads them on first
    /// use instead of loading in the background, so they never pop in.
    public let isPreloaded: Bool
    let load: @Sendable () -> CGImage?

    public init(key: String, isPreloaded: Bool = false, load: @escaping @Sendable () -> CGImage?) {
        self.key = key
        self.isPreloaded = isPreloaded
        self.load = load
    }

    /// An image file, decoded and downsampled so its longest side is at most
    /// `maxPixelSize` (keeps a wall of posters from holding full-size
    /// textures).
    public static func file(_ url: URL, maxPixelSize: Int) -> MUIImageSource {
        MUIImageSource(key: "file:\(url.path)#\(maxPixelSize)") {
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
            ]
            return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        }
    }

    /// An image the host already has in memory (e.g. a rasterized symbol).
    public static func image(_ image: CGImage, key: String) -> MUIImageSource {
        MUIImageSource(key: key, isPreloaded: true) { image }
    }

    public static func == (lhs: MUIImageSource, rhs: MUIImageSource) -> Bool {
        lhs.key == rhs.key
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(key)
    }
}
