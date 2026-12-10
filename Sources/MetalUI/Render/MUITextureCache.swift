//
//  MUITextureCache.swift
//  MetalUI
//
//  Image textures keyed by MUIImageSource.key. File images decode off the
//  main thread (the first frames simply skip them; `onLoad` asks the host
//  to redraw when they arrive); preloaded images upload synchronously.
//  Pixels are normalized to premultiplied BGRA8 in sRGB so every source
//  reaches MUIImage.metal in one known format. Least-recently-drawn
//  textures are evicted past `capacity`.
//

import CoreGraphics
import Metal

final class MUITextureCache {

    struct Entry {
        let texture: MTLTexture
        /// Texture size in pixels (for content-mode math).
        let size: MUISize
        var lastUsedFrame: Int

        var byteCount: Int { Int(size.width) * Int(size.height) * 4 }
    }

    /// Called on the main actor when a background load finishes.
    var onLoad: (() -> Void)?
    /// Upper bound on texture memory kept for images not drawn this frame.
    /// Full-screen backdrops are several MB each, so a count limit alone
    /// isn't enough on memory-constrained devices (Apple TV).
    var byteBudget: Int = 256 * 1024 * 1024

    private let device: MTLDevice
    private let capacity: Int
    private var entries: [String: Entry] = [:]
    private var totalBytes = 0
    private var loading: Set<String> = []
    /// Failed loads and when they failed; retried after `retryInterval`
    /// (a remote image can fail while its server is briefly unreachable).
    private var failed: [String: Date] = [:]
    private static let retryInterval: TimeInterval = 30
    private var frame = 0

    init(device: MTLDevice, capacity: Int = 400) {
        self.device = device
        self.capacity = capacity
    }

    func beginFrame() {
        frame += 1
        guard entries.count > capacity || totalBytes > byteBudget else { return }
        // Drop the least recently drawn until under both limits (never an
        // image drawn last frame — it's probably still on screen).
        for (key, entry) in entries.sorted(by: { $0.value.lastUsedFrame < $1.value.lastUsedFrame }) {
            guard entries.count > capacity || totalBytes > byteBudget,
                  entry.lastUsedFrame < frame - 1 else { break }
            entries[key] = nil
            totalBytes -= entry.byteCount
        }
    }

    /// The texture for `source`, or nil while it's loading (or failed).
    func entry(for source: MUIImageSource) -> Entry? {
        let key = source.key
        if var entry = entries[key] {
            entry.lastUsedFrame = frame
            entries[key] = entry
            return entry
        }
        guard !loading.contains(key) else { return nil }
        if let failedAt = failed[key] {
            guard Date().timeIntervalSince(failedAt) > Self.retryInterval else { return nil }
            failed[key] = nil
        }

        if source.isPreloaded {
            return store(key, Self.makeTexture(device: device, image: source.load()))
        }

        loading.insert(key)
        let device = device
        let load = source.load
        Task { [weak self] in
            let texture = await Task.detached(priority: .userInitiated) {
                Self.makeTexture(device: device, image: load())
            }.value
            guard let self else { return }
            self.loading.remove(key)
            if self.store(key, texture) != nil { self.onLoad?() }
        }
        return nil
    }

    func removeAll() {
        entries.removeAll()
        totalBytes = 0
        failed.removeAll()
    }

    @discardableResult
    private func store(_ key: String, _ made: (MTLTexture, MUISize)?) -> Entry? {
        guard let (texture, size) = made else {
            failed[key] = Date()
            return nil
        }
        let entry = Entry(texture: texture, size: size, lastUsedFrame: frame)
        if let old = entries[key] { totalBytes -= old.byteCount }
        entries[key] = entry
        totalBytes += entry.byteCount
        return entry
    }

    // MARK: - Upload

    /// Redraws `image` into premultiplied BGRA8 sRGB and uploads it.
    nonisolated private static func makeTexture(device: MTLDevice, image: CGImage?) -> (MTLTexture, MUISize)? {
        guard let image, image.width > 0, image.height > 0 else { return nil }
        let width = image.width, height = image.height
        let bytesPerRow = width * 4
        var pixels = [UInt8](repeating: 0, count: bytesPerRow * height)
        let bitmapInfo = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: &pixels, width: width, height: height,
                                      bitsPerComponent: 8, bytesPerRow: bytesPerRow,
                                      space: space, bitmapInfo: bitmapInfo) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))

        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        descriptor.usage = [.shaderRead]
        #if os(iOS) || os(tvOS)
        descriptor.storageMode = .shared
        #else
        descriptor.storageMode = .managed
        #endif
        guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        texture.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0,
                        withBytes: pixels, bytesPerRow: bytesPerRow)
        texture.label = "MetalUI.image"
        return (texture, MUISize(width: Float(width), height: Float(height)))
    }
}
