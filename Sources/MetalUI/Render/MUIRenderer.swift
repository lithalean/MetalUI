//
//  MUIRenderer.swift
//  MetalUI
//
//  The single MTKViewDelegate. Owns the device, one command queue, the
//  pipeline cache, the font atlases, the image textures, and the buffer
//  pool. Per frame it asks the host for the current scene description,
//  resolves it into one MUIDrawList, batches primitives by kind into shared
//  dynamic buffers, and encodes everything into ONE render command encoder
//  presenting ONE drawable. This replaces the legacy stack of per-widget
//  MTKViewDelegates (each with its own command queue and present) — see the
//  anti-pattern in MenuFeature's MenuWindowRenderer.
//
//  Layout space: by default (contentScale 1) the scene is laid out in
//  DRAWABLE PIXELS so the legacy design constants (1150×832 panel etc.) keep
//  their exact on-screen size — the legacy renderers fed drawableSize into
//  MenuLayoutMetrics, and Phase 2 pixel-parity depends on matching that.
//  Desktop hosts set contentScale to the backing scale factor to lay out in
//  points; glyph atlases are then baked at that scale so text stays sharp.
//
//  Ordering: the draw list is split into segments at every clip change and
//  `.layer` break. Segments draw in emission order; within one segment the
//  batches go panels → images → custom → indicators → text. A list with no
//  clips or layers (every game screen) is one segment, exactly the original
//  single-pass batching.
//
//  Glass (MUIMaterialCmd): a frame containing glass draws into an offscreen
//  texture instead. At each glass group the pass ends, what's been drawn is
//  blurred (quarter size, MPS), the panes draw sampling that blur, and the
//  pass continues on top; finally the frame is copied to the drawable.
//  Frames without glass take the single-pass path unchanged.
//

import Metal
import MetalKit
import MetalPerformanceShaders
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
    /// Retained scroll offsets for scroll views; hosts route scroll input here.
    public let scroll = MUIScrollEngine()
    /// Pixels per layout unit. 1 (default) = lay out in drawable pixels;
    /// a desktop host sets the window's backing scale to lay out in points.
    public var contentScale: Float = 1
    /// Texture memory (bytes) kept for images that aren't on screen; least
    /// recently drawn images are dropped beyond it. Default 256 MB.
    public var imageMemoryBudget: Int {
        get { textures.byteBudget }
        set { textures.byteBudget = newValue }
    }
    /// Called (on the main actor, outside the draw) when another frame is
    /// needed: an animation is still moving, an image finished loading, or a
    /// widget asked for one. Hosts that draw on demand redraw from here;
    /// continuously drawing hosts can ignore it.
    public var onNeedsRedraw: (() -> Void)?
    /// Tests override this for deterministic animation stepping.
    var fixedDeltaTime: Float?

    private var lastFrameTime: CFTimeInterval?
    private var redrawRequested = false

    // MARK: - GPU state

    private struct AtlasKey: Hashable {
        let font: MUIFont
        let scale: Float
    }

    private let device: MTLDevice
    private let commandQueue: MTLCommandQueue
    private let bufferPool: MUIBufferPool
    private let textures: MUITextureCache
    private var pipelines: MUIPipelineCache?
    private var samplerState: MTLSamplerState?
    private var atlases: [AtlasKey: MUIFontAtlas] = [:]
    // Glass (MUIMaterialCmd): offscreen frame + blur, made on first use
    private var offscreen: OffscreenTargets?
    private var downscaler: MPSImageBilinearScale?
    private var blurKernels: [Int: MPSImageGaussianBlur] = [:]

    private let inFlight = DispatchSemaphore(value: MUIBufferPool.maxFramesInFlight)
    private var frameIndex = 0
    /// Change detection for `renderImageIfChanged`: the last offscreen
    /// frame's commands and pixel size, and whether `render` skipped.
    private var lastOffscreenFrame: (list: MUIDrawList, size: MUISize)?
    private var skipsUnchangedFrame = false
    private var skippedFrame = false
    /// The last offscreen render target, reused while the size holds (menu
    /// bar items render the same size every second).
    private var offscreenTexture: MTLTexture?
    /// Set when `render` completed a full pass (so the target was cleared
    /// and drawn). Early exits (an empty scene, a GPU failure) leave it
    /// false, and a reused target would still hold the previous frame.
    private var completedPass = false
    private var warnedMissingLibrary = false

    // MARK: - Init

    public init?(device: MTLDevice) {
        guard let queue = device.makeCommandQueue() else { return nil }
        self.device = device
        self.commandQueue = queue
        self.bufferPool = MUIBufferPool(device: device)
        self.textures = MUITextureCache(device: device)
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

        textures.onLoad = { [weak self] in self?.onNeedsRedraw?() }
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

    // MARK: - Segments

    /// One run of the draw list between clip changes / layer breaks.
    private struct Segment {
        /// nil = the whole render target.
        var scissor: MTLScissorRect?
        /// Inside a clip with no visible area: everything is dropped.
        var isClippedAway = false
        var panels: [MUIPanelInstance] = []
        var imageRuns: [(texture: MTLTexture, instances: [MUIImageInstance])] = []
        var hooks: [MUIEncodeHook] = []
        var indicators: [MUIIndicatorInstance] = []
        var glyphRuns: [(atlas: MUIFontAtlas, instances: [MUIGlyphInstance])] = []
        var glyphRunIndex: [ObjectIdentifier: Int] = [:]

        var isEmpty: Bool {
            panels.isEmpty && imageRuns.isEmpty && hooks.isEmpty && indicators.isEmpty && glyphRuns.isEmpty
        }
    }

    // MARK: - Encode core

    /// The whole frame: scene → draw list → segments of batches → ONE
    /// encoder. Split from draw(in:) so tests can render into an offscreen
    /// texture and verify pixels without an MTKView. `viewportSize` is the
    /// render target in pixels. `waitUntilCompleted` is for that offscreen
    /// path only.
    func render(viewportSize pixelSize: MUISize,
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

        let scale = max(contentScale, 0.01)
        let viewport = MUISize(width: pixelSize.width / scale, height: pixelSize.height / scale)

        redrawRequested = false
        store.beginFrame(deltaTime: dt)
        focus.beginFrame()
        scroll.beginFrame()
        textures.beginFrame()
        let context = MUIContext(
            viewportSize: viewport, theme: theme, store: store, focus: focus,
            measureText: { [weak self] text, font in
                self?.atlas(for: font)?.measure(text)
                    ?? Float(text.count) * font.pointSize * 0.55
            },
            fontMetrics: { [weak self] font in
                guard let atlas = self?.atlas(for: font) else {
                    return MUIFontMetrics(ascent: font.pointSize * 0.8, descent: font.pointSize * 0.2,
                                          lineHeight: font.pointSize * 1.2)
                }
                return MUIFontMetrics(ascent: atlas.ascent, descent: atlas.descent, lineHeight: atlas.lineHeight)
            },
            scroll: scroll,
            contentScale: scale,
            time: now,
            requestRedraw: { [weak self] in self?.redrawRequested = true })

        // 1. Host description → one draw list (widgets register focusables
        //    and scroll regions as they emit)
        var list = MUIDrawList()
        sceneProvider(context).emit(into: &list, context: context)
        focus.endFrame()
        scroll.endFrame()
        assert(list.clipDepth == 0, "MUIDrawList clip push/pop unbalanced")
        scheduleRedrawIfNeeded()
        if skipsUnchangedFrame {
            if let last = lastOffscreenFrame, last.size == pixelSize, last.list.drawsSame(as: list) {
                skippedFrame = true
                return
            }
            lastOffscreenFrame = (list, pixelSize)
        }
        guard !list.isEmpty else { return }

        // 2. Split into steps: segments (batched by primitive kind) and glass
        //    groups (panes over a blur of everything before them)
        var steps: [Step] = []
        var current = Segment()
        var clipStack: [MUIRect] = []

        func startSegment() {
            if !current.isEmpty { steps.append(.segment(current)) }
            current = Segment()
            if let clip = clipStack.last {
                current.scissor = scissorRect(for: clip, pixelSize: pixelSize)
                current.isClippedAway = current.scissor == nil
            }
        }

        for command in list.commands {
            switch command {
            case .clip(let rect):
                if let rect {
                    clipStack.append(clipStack.last.map { intersection(rect, $0) } ?? rect)
                } else {
                    _ = clipStack.popLast()
                }
                startSegment()
                continue
            case .layer:
                startSegment()
                continue
            case .material(let cmd):
                guard !current.isClippedAway else { continue }
                startSegment()
                let instance = MUIMaterialInstance(
                    center: cmd.rect.center.simd,
                    halfSize: simd_float2(cmd.rect.width * 0.5, cmd.rect.height * 0.5),
                    tint: cmd.tint.simd, cornerRadius: cmd.cornerRadius,
                    saturation: cmd.saturation, rim: cmd.rim, refraction: cmd.refraction)
                // Panes with nothing drawn between them share one blur
                if case .materials(var group)? = steps.last, Self.sameScissor(group.scissor, current.scissor) {
                    group.instances.append(instance)
                    group.blur = max(group.blur, cmd.blur)
                    steps[steps.count - 1] = .materials(group)
                } else {
                    steps.append(.materials(MaterialGroup(scissor: current.scissor, blur: cmd.blur,
                                                          instances: [instance])))
                }
                continue
            default:
                break
            }
            guard !current.isClippedAway else { continue }

            switch command {
            case .panel(let cmd):
                current.panels.append(MUIPanelInstance(
                    center: cmd.rect.center.simd,
                    halfSize: simd_float2(cmd.rect.width * 0.5, cmd.rect.height * 0.5),
                    fillColor: cmd.color.simd,
                    borderColor: cmd.borderColor.simd,
                    cornerRadius: cmd.cornerRadius,
                    borderWidth: cmd.borderWidth))

            case .indicator(let cmd):
                current.indicators.append(MUIIndicatorInstance(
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
                let key = ObjectIdentifier(atlas)
                let index: Int
                if let existing = current.glyphRunIndex[key] {
                    index = existing
                } else {
                    index = current.glyphRuns.count
                    current.glyphRunIndex[key] = index
                    current.glyphRuns.append((atlas, []))
                }
                current.glyphRuns[index].instances.append(contentsOf: quads.map { quad in
                    MUIGlyphInstance(origin: quad.rect.origin.simd,
                                     size: quad.rect.size.simd,
                                     uvRect: quad.uv,
                                     color: color)
                })

            case .image(let cmd):
                guard let entry = textures.entry(for: cmd.source) else { continue }
                let instance = imageInstance(cmd, textureSize: entry.size)
                if let last = current.imageRuns.last, last.texture === entry.texture {
                    current.imageRuns[current.imageRuns.count - 1].instances.append(instance)
                } else {
                    current.imageRuns.append((entry.texture, [instance]))
                }

            case .custom(let cmd):
                if let hook = cmd.payload as? MUIEncodeHook {
                    current.hooks.append(hook)
                }

            case .clip, .layer, .material:
                continue
            }
        }
        if !current.isEmpty { steps.append(.segment(current)) }
        guard !steps.isEmpty else { return }

        // 3. Encode: one pass, or (with glass) an offscreen pass broken at
        //    each glass group, then a copy to the drawable
        guard let panelPipeline = pipelines.pipeline(for: .panel, pixelFormat: pixelFormat,
                                                     sampleCount: sampleCount),
              let indicatorPipeline = pipelines.pipeline(for: .indicator, pixelFormat: pixelFormat,
                                                         sampleCount: sampleCount),
              let textPipeline = pipelines.pipeline(for: .text, pixelFormat: pixelFormat,
                                                    sampleCount: sampleCount) else { return }
        let usesImages = steps.contains { if case .segment(let segment) = $0 { return !segment.imageRuns.isEmpty }; return false }
        let imagePipeline = usesImages
            ? pipelines.pipeline(for: .image, pixelFormat: pixelFormat, sampleCount: sampleCount)
            : nil
        let usesScissor = steps.contains {
            switch $0 {
            case .segment(let segment): return segment.scissor != nil
            case .materials(let group): return group.scissor != nil
            }
        }
        let fullScissor = MTLScissorRect(x: 0, y: 0, width: Int(pixelSize.width), height: Int(pixelSize.height))
        let hasGlass = steps.contains { if case .materials = $0 { return true }; return false }

        // Glass needs a single-sampled offscreen target and MPS; otherwise
        // panes draw as their tint, made opaque (the "solid" look)
        var glass: (targets: OffscreenTargets, material: MTLRenderPipelineState,
                    composite: MTLRenderPipelineState)?
        if hasGlass, sampleCount == 1, MPSSupportsMTLDevice(device),
           let targets = offscreenTargets(pixelSize: pixelSize, pixelFormat: pixelFormat),
           let material = pipelines.pipeline(for: .material, pixelFormat: pixelFormat),
           let composite = pipelines.pipeline(for: .composite, pixelFormat: pixelFormat) {
            glass = (targets, material, composite)
        }

        inFlight.wait()
        frameIndex += 1
        bufferPool.beginFrame(frameIndex)

        guard let commandBuffer = commandQueue.makeCommandBuffer() else {
            inFlight.signal()
            return
        }
        commandBuffer.label = "MetalUI.frame"
        let semaphore = inFlight
        commandBuffer.addCompletedHandler { _ in semaphore.signal() }

        let uniforms = MUIFrameUniforms(viewportSize: pixelSize.simd, pointScale: scale)
        let frameUniforms = bufferPool.allocate(uniforms)

        func encode(_ segment: Segment, on encoder: MTLRenderCommandEncoder) {
            if usesScissor {
                encoder.setScissorRect(segment.scissor ?? fullScissor)
            }

            if !segment.panels.isEmpty,
               let instances = bufferPool.allocate(segment.panels),
               let frameUniforms {
                encoder.setRenderPipelineState(panelPipeline)
                encoder.setVertexBuffer(instances.buffer, offset: instances.offset, index: 0)
                encoder.setVertexBuffer(frameUniforms.buffer, offset: frameUniforms.offset, index: 1)
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6,
                                       instanceCount: segment.panels.count)
            }

            if let imagePipeline, let samplerState, let frameUniforms {
                for run in segment.imageRuns {
                    guard let instances = bufferPool.allocate(run.instances) else { continue }
                    encoder.setRenderPipelineState(imagePipeline)
                    encoder.setVertexBuffer(instances.buffer, offset: instances.offset, index: 0)
                    encoder.setVertexBuffer(frameUniforms.buffer, offset: frameUniforms.offset, index: 1)
                    encoder.setFragmentTexture(run.texture, index: 0)
                    encoder.setFragmentSamplerState(samplerState, index: 0)
                    encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6,
                                           instanceCount: run.instances.count)
                }
            }

            // Feature-owned content draws over the chrome panels, under
            // indicators/text. Hooks may change any encoder state.
            for hook in segment.hooks {
                hook.encode(MUICustomDrawInfo(encoder: encoder, device: device,
                                              viewportSize: viewport,
                                              pixelFormat: pixelFormat,
                                              sampleCount: sampleCount,
                                              contentScale: scale))
            }

            if !segment.indicators.isEmpty,
               let instances = bufferPool.allocate(segment.indicators),
               let frameUniforms {
                encoder.setRenderPipelineState(indicatorPipeline)
                encoder.setVertexBuffer(instances.buffer, offset: instances.offset, index: 0)
                encoder.setVertexBuffer(frameUniforms.buffer, offset: frameUniforms.offset, index: 1)
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6,
                                       instanceCount: segment.indicators.count)
            }

            if let samplerState, let frameUniforms {
                for run in segment.glyphRuns where !run.instances.isEmpty {
                    guard let instances = bufferPool.allocate(run.instances) else { continue }
                    encoder.setRenderPipelineState(textPipeline)
                    encoder.setVertexBuffer(instances.buffer, offset: instances.offset, index: 0)
                    encoder.setVertexBuffer(frameUniforms.buffer, offset: frameUniforms.offset, index: 1)
                    encoder.setFragmentTexture(run.atlas.texture, index: 0)
                    encoder.setFragmentSamplerState(samplerState, index: 0)
                    encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6,
                                           instanceCount: run.instances.count)
                }
            }
        }

        if let glass {
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = glass.targets.frame
            pass.colorAttachments[0].loadAction = .clear
            pass.colorAttachments[0].storeAction = .store
            pass.colorAttachments[0].clearColor = descriptor.colorAttachments[0].clearColor
            guard var encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else {
                commandBuffer.commit()
                return
            }
            encoder.label = "MetalUI.pass"
            for step in steps {
                switch step {
                case .segment(let segment):
                    encode(segment, on: encoder)
                case .materials(let group):
                    // Blur everything drawn so far, then continue on top of it
                    encoder.endEncoding()
                    blurBackdrop(glass.targets, sigma: group.blur * scale / Float(Self.blurDownsample),
                                 commandBuffer: commandBuffer)
                    pass.colorAttachments[0].loadAction = .load
                    guard let next = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else {
                        commandBuffer.commit()
                        return
                    }
                    encoder = next
                    encoder.label = "MetalUI.glass"
                    guard let instances = bufferPool.allocate(group.instances), let frameUniforms,
                          let samplerState else { continue }
                    encoder.setScissorRect(group.scissor ?? fullScissor)
                    encoder.setRenderPipelineState(glass.material)
                    encoder.setVertexBuffer(instances.buffer, offset: instances.offset, index: 0)
                    encoder.setVertexBuffer(frameUniforms.buffer, offset: frameUniforms.offset, index: 1)
                    encoder.setFragmentBuffer(frameUniforms.buffer, offset: frameUniforms.offset, index: 1)
                    encoder.setFragmentTexture(glass.targets.blurred, index: 0)
                    encoder.setFragmentSamplerState(samplerState, index: 0)
                    encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6,
                                           instanceCount: group.instances.count)
                }
            }
            encoder.endEncoding()

            // The finished frame → the drawable
            guard let output = commandBuffer.makeRenderCommandEncoder(descriptor: descriptor), let samplerState else {
                commandBuffer.commit()
                return
            }
            output.label = "MetalUI.composite"
            output.setRenderPipelineState(glass.composite)
            output.setFragmentTexture(glass.targets.frame, index: 0)
            output.setFragmentSamplerState(samplerState, index: 0)
            output.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6)
            output.endEncoding()
        } else {
            guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: descriptor) else {
                commandBuffer.commit()
                return
            }
            encoder.label = "MetalUI.pass"
            for step in steps {
                switch step {
                case .segment(let segment):
                    encode(segment, on: encoder)
                case .materials(let group):
                    // No glass on this target: the tint as an opaque pane
                    var fallback = Segment()
                    fallback.scissor = group.scissor
                    fallback.panels = group.instances.map {
                        MUIPanelInstance(center: $0.center, halfSize: $0.halfSize,
                                         fillColor: simd_float4($0.tint.x, $0.tint.y, $0.tint.z, max($0.tint.w, 0.85)),
                                         borderColor: .zero, cornerRadius: $0.cornerRadius, borderWidth: 0)
                    }
                    encode(fallback, on: encoder)
                }
            }
            encoder.endEncoding()
        }

        if let drawable {
            commandBuffer.present(drawable)
        }
        completedPass = true
        commandBuffer.commit()
        if waitUntilCompleted {
            commandBuffer.waitUntilCompleted()
        }
    }

    // MARK: - Glass

    /// One run of glass panes over the same blurred backdrop.
    private struct MaterialGroup {
        var scissor: MTLScissorRect?
        /// Largest blur (sigma, layout units) in the group
        var blur: Float
        var instances: [MUIMaterialInstance]
    }

    private enum Step {
        case segment(Segment)
        case materials(MaterialGroup)
    }

    /// The offscreen frame (glass frames render here, then copy out) and
    /// the quarter-size backdrop + its blur.
    private struct OffscreenTargets {
        let frame: MTLTexture
        let small: MTLTexture
        let blurred: MTLTexture
    }

    /// The backdrop is blurred at 1/4 resolution: a heavy blur loses
    /// nothing, and it's 16× fewer pixels.
    private static let blurDownsample = 4

    private static func sameScissor(_ a: MTLScissorRect?, _ b: MTLScissorRect?) -> Bool {
        switch (a, b) {
        case (nil, nil): return true
        case let (a?, b?): return a.x == b.x && a.y == b.y && a.width == b.width && a.height == b.height
        default: return false
        }
    }

    private func offscreenTargets(pixelSize: MUISize, pixelFormat: MTLPixelFormat) -> OffscreenTargets? {
        let width = Int(pixelSize.width), height = Int(pixelSize.height)
        if let targets = offscreen, targets.frame.width == width, targets.frame.height == height,
           targets.frame.pixelFormat == pixelFormat {
            return targets
        }
        func texture(_ w: Int, _ h: Int, _ usage: MTLTextureUsage) -> MTLTexture? {
            let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: pixelFormat, width: max(w, 1),
                                                                height: max(h, 1), mipmapped: false)
            desc.usage = usage
            desc.storageMode = .private
            return device.makeTexture(descriptor: desc)
        }
        let small = (width / Self.blurDownsample, height / Self.blurDownsample)
        guard let frame = texture(width, height, [.renderTarget, .shaderRead]),
              let reduced = texture(small.0, small.1, [.shaderRead, .shaderWrite]),
              let blurred = texture(small.0, small.1, [.shaderRead, .shaderWrite]) else { return nil }
        frame.label = "MetalUI.offscreen"
        let targets = OffscreenTargets(frame: frame, small: reduced, blurred: blurred)
        offscreen = targets
        return targets
    }

    /// Frame → quarter size → Gaussian blur (`sigma` in quarter-size pixels).
    private func blurBackdrop(_ targets: OffscreenTargets, sigma: Float, commandBuffer: MTLCommandBuffer) {
        let scaler = downscaler ?? MPSImageBilinearScale(device: device)
        downscaler = scaler
        scaler.encode(commandBuffer: commandBuffer, sourceTexture: targets.frame, destinationTexture: targets.small)
        // Kernels cached by half-pixel sigma steps
        let key = Int((min(max(sigma, 0.5), 40) * 2).rounded())
        let kernel = blurKernels[key] ?? {
            let blur = MPSImageGaussianBlur(device: device, sigma: Float(key) / 2)
            blur.edgeMode = .clamp
            return blur
        }()
        blurKernels[key] = kernel
        kernel.encode(commandBuffer: commandBuffer, sourceTexture: targets.small, destinationTexture: targets.blurred)
    }

    // MARK: - Helpers

    /// Asks the host for another frame when an animation is still moving or
    /// a widget requested one. Deferred so on-demand hosts don't re-enter
    /// their draw.
    private func scheduleRedrawIfNeeded() {
        guard redrawRequested || store.hasActiveAnimations, onNeedsRedraw != nil else { return }
        DispatchQueue.main.async { [weak self] in self?.onNeedsRedraw?() }
    }

    /// Resolves an image's content mode against its texture size.
    private func imageInstance(_ cmd: MUIImageCmd, textureSize: MUISize) -> MUIImageInstance {
        var rect = cmd.rect
        var uv = simd_float4(0, 0, 1, 1)
        let imageAspect = textureSize.width / max(textureSize.height, 1)
        let rectAspect = rect.width / max(rect.height, 0.0001)
        switch cmd.contentMode {
        case .stretch:
            break
        case .fit:
            if imageAspect > rectAspect {
                let height = rect.width / imageAspect
                rect = MUIRect(x: rect.minX, y: rect.midY - height * 0.5, width: rect.width, height: height)
            } else {
                let width = rect.height * imageAspect
                rect = MUIRect(x: rect.midX - width * 0.5, y: rect.minY, width: width, height: rect.height)
            }
        case .fitBottomLeading:
            if imageAspect > rectAspect {
                let height = rect.width / imageAspect
                rect = MUIRect(x: rect.minX, y: rect.maxY - height, width: rect.width, height: height)
            } else {
                let width = rect.height * imageAspect
                rect = MUIRect(x: rect.minX, y: rect.minY, width: width, height: rect.height)
            }
        case .fill:
            if imageAspect > rectAspect {
                let visible = rectAspect / imageAspect
                uv = simd_float4((1 - visible) * 0.5, 0, visible, 1)
            } else {
                let visible = imageAspect / rectAspect
                uv = simd_float4(0, (1 - visible) * 0.5, 1, visible)
            }
        }
        let tint = cmd.tint ?? .white
        return MUIImageInstance(origin: rect.origin.simd, size: rect.size.simd, uvRect: uv,
                                tint: tint.simd, cornerRadius: cmd.cornerRadius,
                                isTemplate: cmd.tint == nil ? 0 : 1, opacity: cmd.opacity)
    }

    /// A layout-space clip as a pixel scissor rect inside the target, or nil
    /// if nothing of it is visible.
    private func scissorRect(for rect: MUIRect, pixelSize: MUISize) -> MTLScissorRect? {
        let scale = max(contentScale, 0.01)
        let x0 = max(0, (rect.minX * scale).rounded(.down))
        let y0 = max(0, (rect.minY * scale).rounded(.down))
        let x1 = min(pixelSize.width, (rect.maxX * scale).rounded(.up))
        let y1 = min(pixelSize.height, (rect.maxY * scale).rounded(.up))
        guard x1 > x0, y1 > y0 else { return nil }
        return MTLScissorRect(x: Int(x0), y: Int(y0), width: Int(x1 - x0), height: Int(y1 - y0))
    }

    private func intersection(_ a: MUIRect, _ b: MUIRect) -> MUIRect {
        let minX = max(a.minX, b.minX), maxX = min(a.maxX, b.maxX)
        let minY = max(a.minY, b.minY), maxY = min(a.maxY, b.maxY)
        return MUIRect(x: minX, y: minY, width: max(0, maxX - minX), height: max(0, maxY - minY))
    }

    // MARK: - Atlas cache

    private func atlas(for font: MUIFont) -> MUIFontAtlas? {
        let key = AtlasKey(font: font, scale: max(contentScale, 1))
        if let cached = atlases[key] { return cached }
        guard let baked = MUIFontAtlas.make(device: device, font: font, scale: key.scale) else { return nil }
        atlases[key] = baked
        return baked
    }
}

// MARK: - Offscreen rendering (tests, previews, visual diffing)

import CoreGraphics

extension MUIRenderer {

    /// Renders the current scene into an offscreen texture and returns it as
    /// a CGImage. `size` is in pixels (the layout viewport is `size /
    /// contentScale`). Tooling path — snapshot previews (which can't capture
    /// presented CAMetalLayer drawables) and the Phase 2 pixel-parity
    /// diffing harness use this; the game path is draw(in:).
    public func renderImage(size: MUISize) -> CGImage? {
        lastOffscreenFrame = nil
        return offscreenImage(size: size)
    }

    /// The result of `renderImageIfChanged`.
    public enum OffscreenFrame {
        /// The scene drew something new.
        case image(CGImage)
        /// The scene drew exactly what the previous call drew (same commands,
        /// same size): the GPU wasn't used and the last image still stands.
        case unchanged
        /// No image could be made (zero size, no texture).
        case failed
    }

    /// Like `renderImage`, but skips the GPU pass, the readback and the
    /// image when the scene emits the same draw commands at the same size as
    /// the previous call. The scene is still built (so observation tracking
    /// and focus stay current). For hosts that redraw on a timer but rarely
    /// change, such as menu bar items. Scenes with images or custom content
    /// always render. `renderImage` resets the comparison.
    public func renderImageIfChanged(size: MUISize) -> OffscreenFrame {
        skipsUnchangedFrame = true
        skippedFrame = false
        defer { skipsUnchangedFrame = false }
        let image = offscreenImage(size: size)
        if skippedFrame { return .unchanged }
        return image.map(OffscreenFrame.image) ?? .failed
    }

    private func offscreenImage(size: MUISize) -> CGImage? {
        let width = Int(size.width), height = Int(size.height)
        guard width > 0, height > 0 else { return nil }

        let texture: MTLTexture
        if let cached = offscreenTexture, cached.width == width, cached.height == height {
            texture = cached
        } else {
            let texDesc = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
            texDesc.usage = [.renderTarget]
            texDesc.storageMode = .shared
            guard let made = device.makeTexture(descriptor: texDesc) else { return nil }
            offscreenTexture = made
            texture = made
        }

        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)

        completedPass = false
        render(viewportSize: size, descriptor: pass, pixelFormat: .bgra8Unorm,
               sampleCount: 1, drawable: nil, waitUntilCompleted: true)
        if skippedFrame { return nil }

        let bytesPerRow = width * 4
        var bytes = [UInt8](repeating: 0, count: bytesPerRow * height)
        // No pass: the frame is transparent (the zeroed bytes), not
        // whatever the reused target held before.
        if completedPass {
            bytes.withUnsafeMutableBytes { buf in
                texture.getBytes(buf.baseAddress!, bytesPerRow: bytesPerRow,
                                 from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
            }
        }

        // Straight-alpha src-over onto a transparent clear yields
        // premultiplied values, matching this bitmap layout.
        let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue
            | CGBitmapInfo.byteOrder32Little.rawValue)
        guard let context = CGContext(
            data: &bytes, width: width, height: height,
            bitsPerComponent: 8, bytesPerRow: bytesPerRow,
            space: MUIColorSpace.output ?? CGColorSpaceCreateDeviceRGB(), bitmapInfo: bitmapInfo.rawValue
        ) else { return nil }
        return context.makeImage()
    }
}
