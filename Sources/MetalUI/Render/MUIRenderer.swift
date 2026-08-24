//
//  MUIRenderer.swift
//  MetalUI
//
//  The single MTKViewDelegate. Owns the device, one command queue, the
//  pipeline cache, the font atlases, and the buffer pool. Per frame it asks
//  the host for the current scene description, resolves it into one
//  MUIDrawList, batches primitives by kind into shared dynamic buffers, and
//  encodes everything into ONE render command encoder presenting ONE
//  drawable. This replaces the legacy stack of per-widget MTKViewDelegates
//  (each with its own command queue and present) — see the anti-pattern in
//  MenuFeature's MenuWindowRenderer.
//
//  Layout space: the scene is laid out in DRAWABLE PIXELS (pointScale 1) so
//  the legacy design constants (1150×832 panel etc.) keep their exact
//  on-screen size — the legacy renderers fed drawableSize into
//  MenuLayoutMetrics, and Phase 2 pixel-parity depends on matching that.
//  The shaders already take a pointScale uniform if a points-based space is
//  ever wanted for a new host.
//

import Metal
import MetalKit
import QuartzCore
import simd

public final class MUIRenderer: NSObject, MTKViewDelegate {

    // MARK: - Host inputs

    /// The host's declarative description, rebuilt on demand each frame.
    public var sceneProvider: ((MUIContext) -> MUIScene)?
    public var theme: MUITheme = .game
    /// Injected by the host (it holds the reference and feeds it
    /// MUIInputEvents); defaults to a renderer-owned engine.
    public var focus = MUIFocusEngine()
    /// Retained per-widget animation state (scroll/focus/animation phase).
    public let store = MUIRetainedStore()
    /// Tests override this for deterministic animation stepping.
    var fixedDeltaTime: Float?

    private var lastFrameTime: CFTimeInterval?

    // MARK: - GPU state

    private let device: MTLDevice
    private let commandQueue: MTLCommandQueue
    private let bufferPool: MUIBufferPool
    private var pipelines: MUIPipelineCache?
    private var samplerState: MTLSamplerState?
    private var atlases: [MUIFont: MUIFontAtlas] = [:]

    private let inFlight = DispatchSemaphore(value: MUIBufferPool.maxFramesInFlight)
    private var frameIndex = 0
    private var warnedMissingLibrary = false

    // MARK: - Init

    public init?(device: MTLDevice) {
        guard let queue = device.makeCommandQueue() else { return nil }
        self.device = device
        self.commandQueue = queue
        self.bufferPool = MUIBufferPool(device: device)
        super.init()

        if let library = MUIShaderLibrary.make(device) {
            self.pipelines = MUIPipelineCache(device: device, library: library)
        }

        let samplerDesc = MTLSamplerDescriptor()
        samplerDesc.minFilter = .linear
        samplerDesc.magFilter = .linear
        samplerDesc.sAddressMode = .clampToEdge
        samplerDesc.tAddressMode = .clampToEdge
        self.samplerState = device.makeSamplerState(descriptor: samplerDesc)
    }

    // MARK: - MTKViewDelegate

    public func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    public func draw(in view: MTKView) {
        guard view.drawableSize.width > 0, view.drawableSize.height > 0,
              let descriptor = view.currentRenderPassDescriptor else { return }
        render(viewportSize: MUISize(width: Float(view.drawableSize.width),
                                     height: Float(view.drawableSize.height)),
               descriptor: descriptor,
               pixelFormat: view.colorPixelFormat,
               sampleCount: view.sampleCount,
               drawable: view.currentDrawable)
    }

    // MARK: - Encode core

    /// The whole frame: scene → draw list → batches → ONE encoder. Split
    /// from draw(in:) so tests can render into an offscreen texture and
    /// verify pixels without an MTKView. `waitUntilCompleted` is for that
    /// offscreen path only.
    func render(viewportSize viewport: MUISize,
                descriptor: MTLRenderPassDescriptor,
                pixelFormat: MTLPixelFormat,
                sampleCount: Int,
                drawable: MTLDrawable?,
                waitUntilCompleted: Bool = false) {
        guard let sceneProvider else { return }

        guard let pipelines else {
            // No metallib (e.g. a non-Xcode build) — stay dark rather than crash.
            if !warnedMissingLibrary {
                warnedMissingLibrary = true
                assertionFailure("MetalUI: shader library missing from Bundle.module — MUIRenderer will not draw")
            }
            return
        }

        // Frame delta for retained animation (clamped so a background stall
        // doesn't teleport springs)
        let now = CACurrentMediaTime()
        let dt: Float
        if let fixedDeltaTime {
            dt = fixedDeltaTime
        } else if let lastFrameTime {
            dt = min(max(Float(now - lastFrameTime), 0), 1.0 / 15.0)
        } else {
            dt = 0
        }
        lastFrameTime = now

        store.beginFrame(deltaTime: dt)
        focus.beginFrame()
        let context = MUIContext(
            viewportSize: viewport, theme: theme, store: store, focus: focus,
            measureText: { [weak self] text, font in
                self?.atlas(for: font)?.measure(text)
                    ?? Float(text.count) * font.pointSize * 0.55
            })

        // 1. Host description → one draw list (widgets register focusables
        //    as they emit)
        var list = MUIDrawList()
        sceneProvider(context).emit(into: &list, context: context)
        focus.endFrame()
        assert(list.clipDepth == 0, "MUIDrawList clip push/pop unbalanced")
        guard !list.isEmpty else { return }

        // 2. Batch by primitive kind (instances per pipeline, glyphs per font)
        var panelInstances: [MUIPanelInstance] = []
        var indicatorInstances: [MUIIndicatorInstance] = []
        var customHooks: [MUIEncodeHook] = []
        var glyphRuns: [(font: MUIFont, instances: [MUIGlyphInstance])] = []
        var glyphRunIndex: [MUIFont: Int] = [:]

        for command in list.commands {
            switch command {
            case .panel(let cmd):
                panelInstances.append(MUIPanelInstance(
                    center: cmd.rect.center.simd,
                    halfSize: simd_float2(cmd.rect.width * 0.5, cmd.rect.height * 0.5),
                    fillColor: cmd.color.simd,
                    borderColor: cmd.borderColor.simd,
                    cornerRadius: cmd.cornerRadius,
                    borderWidth: cmd.borderWidth))

            case .indicator(let cmd):
                indicatorInstances.append(MUIIndicatorInstance(
                    center: cmd.rect.center.simd,
                    halfSize: simd_float2(cmd.rect.width * 0.5, cmd.rect.height * 0.5),
                    color: (cmd.confirmed ? theme.confirmedSelectionColor : cmd.color).simd,
                    cornerRadius: cmd.cornerRadius))

            case .text(let cmd):
                guard let atlas = atlas(for: cmd.font) else { continue }
                var originX = cmd.position.x
                switch cmd.hAlign {
                case .leading:  break
                case .center:   originX -= atlas.measure(cmd.text) * 0.5
                case .trailing: originX -= atlas.measure(cmd.text)
                }
                let baseline = MUIPoint(
                    x: originX,
                    y: atlas.baselineY(for: cmd.vAlign, anchorY: cmd.position.y))

                let color = cmd.color.simd
                let quads = atlas.glyphQuads(for: cmd.text, baselineAt: baseline)
                let index: Int
                if let existing = glyphRunIndex[cmd.font] {
                    index = existing
                } else {
                    index = glyphRuns.count
                    glyphRunIndex[cmd.font] = index
                    glyphRuns.append((cmd.font, []))
                }
                glyphRuns[index].instances.append(contentsOf: quads.map { quad in
                    MUIGlyphInstance(origin: quad.rect.origin.simd,
                                     size: quad.rect.size.simd,
                                     uvRect: quad.uv,
                                     color: color)
                })

            case .custom(let cmd):
                if let hook = cmd.payload as? MUIEncodeHook {
                    customHooks.append(hook)
                }

            case .clip:
                // Scissor batching arrives with MUIList/MUIGrid (Phase 3);
                // nothing emits clips yet.
                continue
            }
        }

        // 3. One encoder, one present
        guard let panelPipeline = pipelines.pipeline(for: .panel, pixelFormat: pixelFormat,
                                                     sampleCount: sampleCount),
              let indicatorPipeline = pipelines.pipeline(for: .indicator, pixelFormat: pixelFormat,
                                                         sampleCount: sampleCount),
              let textPipeline = pipelines.pipeline(for: .text, pixelFormat: pixelFormat,
                                                    sampleCount: sampleCount) else { return }

        inFlight.wait()
        frameIndex += 1
        bufferPool.beginFrame(frameIndex)

        guard let commandBuffer = commandQueue.makeCommandBuffer(),
              let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: descriptor) else {
            inFlight.signal()
            return
        }
        commandBuffer.label = "MetalUI.frame"
        encoder.label = "MetalUI.pass"

        let semaphore = inFlight
        commandBuffer.addCompletedHandler { _ in semaphore.signal() }

        let uniforms = MUIFrameUniforms(viewportSize: viewport.simd, pointScale: 1)
        let frameUniforms = bufferPool.allocate(uniforms)

        if !panelInstances.isEmpty,
           let instances = bufferPool.allocate(panelInstances),
           let frameUniforms {
            encoder.setRenderPipelineState(panelPipeline)
            encoder.setVertexBuffer(instances.buffer, offset: instances.offset, index: 0)
            encoder.setVertexBuffer(frameUniforms.buffer, offset: frameUniforms.offset, index: 1)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6,
                                   instanceCount: panelInstances.count)
        }

        // Feature-owned content draws over the chrome panels, under
        // indicators/text. Hooks may change any encoder state.
        for hook in customHooks {
            hook.encode(MUICustomDrawInfo(encoder: encoder, device: device,
                                          viewportSize: viewport))
        }

        if !indicatorInstances.isEmpty,
           let instances = bufferPool.allocate(indicatorInstances),
           let frameUniforms {
            encoder.setRenderPipelineState(indicatorPipeline)
            encoder.setVertexBuffer(instances.buffer, offset: instances.offset, index: 0)
            encoder.setVertexBuffer(frameUniforms.buffer, offset: frameUniforms.offset, index: 1)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6,
                                   instanceCount: indicatorInstances.count)
        }

        if let samplerState, let frameUniforms {
            for run in glyphRuns where !run.instances.isEmpty {
                guard let atlas = atlases[run.font],
                      let instances = bufferPool.allocate(run.instances) else { continue }
                encoder.setRenderPipelineState(textPipeline)
                encoder.setVertexBuffer(instances.buffer, offset: instances.offset, index: 0)
                encoder.setVertexBuffer(frameUniforms.buffer, offset: frameUniforms.offset, index: 1)
                encoder.setFragmentTexture(atlas.texture, index: 0)
                encoder.setFragmentSamplerState(samplerState, index: 0)
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6,
                                       instanceCount: run.instances.count)
            }
        }

        encoder.endEncoding()
        if let drawable {
            commandBuffer.present(drawable)
        }
        commandBuffer.commit()
        if waitUntilCompleted {
            commandBuffer.waitUntilCompleted()
        }
    }

    // MARK: - Atlas cache

    private func atlas(for font: MUIFont) -> MUIFontAtlas? {
        if let cached = atlases[font] { return cached }
        guard let baked = MUIFontAtlas.make(device: device, font: font) else { return nil }
        atlases[font] = baked
        return baked
    }
}

// MARK: - Offscreen rendering (tests, previews, visual diffing)

import CoreGraphics

extension MUIRenderer {

    /// Renders the current scene into an offscreen texture and returns it as
    /// a CGImage. Tooling path — snapshot previews (which can't capture
    /// presented CAMetalLayer drawables) and the Phase 2 pixel-parity
    /// diffing harness use this; the game path is draw(in:).
    public func renderImage(size: MUISize) -> CGImage? {
        let width = Int(size.width), height = Int(size.height)
        guard width > 0, height > 0 else { return nil }

        let texDesc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        texDesc.usage = [.renderTarget]
        texDesc.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: texDesc) else { return nil }

        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)

        render(viewportSize: size, descriptor: pass, pixelFormat: .bgra8Unorm,
               sampleCount: 1, drawable: nil, waitUntilCompleted: true)

        let bytesPerRow = width * 4
        var bytes = [UInt8](repeating: 0, count: bytesPerRow * height)
        bytes.withUnsafeMutableBytes { buf in
            texture.getBytes(buf.baseAddress!, bytesPerRow: bytesPerRow,
                             from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        }

        // Straight-alpha src-over onto a transparent clear yields
        // premultiplied values, matching this bitmap layout.
        let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue
            | CGBitmapInfo.byteOrder32Little.rawValue)
        guard let context = CGContext(
            data: &bytes, width: width, height: height,
            bitsPerComponent: 8, bytesPerRow: bytesPerRow,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: bitmapInfo.rawValue
        ) else { return nil }
        return context.makeImage()
    }
}
