//
//  MUIHostView.swift
//  MetalUI
//
//  AppKit host for a whole-window MetalUI interface (no SwiftUI): an
//  MTKView driving one MUIRenderer, laid out in points at the window's
//  backing scale, translating mouse / scroll wheel / keyboard into MetalUI
//  input, and accepting file drops.
//
//  Drawing is on demand (design doc §18.4): nothing renders while the UI is
//  idle. A frame is drawn when
//    • @Observable state the scene read last frame changes (the scene is
//      built inside withObservationTracking),
//    • input changes hover/press/scroll state,
//    • the renderer asks (animation in flight, image loaded, spinner), or
//    • the view resizes or changes backing scale.
//

#if os(macOS)
import AppKit
import MetalKit
import Observation

open class MUIHostView: MTKView {

    public let renderer: MUIRenderer
    public var focus: MUIFocusEngine { renderer.focus }

    /// The interface, rebuilt each frame from host state.
    public var scene: ((MUIContext) -> MUIScene)? {
        didSet { needsDisplay = true }
    }

    /// Files dropped on the view, with the drop point in layout space.
    /// Return true if accepted.
    public var onFileDrop: (([URL], MUIPoint) -> Bool)?
    /// A file drag moving over the view (point in layout space), or nil when
    /// it leaves / ends — for drop-target highlighting.
    public var onFileDragChange: ((MUIPoint?) -> Void)?
    /// Called on mouse down, before MetalUI sees it. Return true to consume
    /// the click (e.g. a click outside a modal panel closes it).
    public var onPointerDown: ((MUIPoint) -> Bool)?

    /// Scroll-wheel multiplier for non-precise (notched) mice.
    public var lineScrollAmount: Float = 12

    /// Fails without a Metal device. Pass `MTLCreateSystemDefaultDevice()`.
    public init?(device: MTLDevice?) {
        guard let device, let renderer = MUIRenderer(device: device) else { return nil }
        self.renderer = renderer
        super.init(frame: .zero, device: device)

        delegate = renderer
        colorPixelFormat = .bgra8Unorm
        applyMUIOutputColorSpace()
        isPaused = true
        enableSetNeedsDisplay = true
        autoResizeDrawable = true

        renderer.sceneProvider = { [weak self] context in
            guard let self, let scene = self.scene else { return MUIScene() }
            return withObservationTracking {
                scene(context)
            } onChange: { [weak self] in
                DispatchQueue.main.async { self?.needsDisplay = true }
            }
        }
        renderer.onNeedsRedraw = { [weak self] in self?.needsDisplay = true }
        registerForDraggedTypes([.fileURL])
    }

    public required init(coder: NSCoder) {
        fatalError("MUIHostView is created in code")
    }

    // MARK: - Geometry

    /// Window coordinates → layout space (points, top-left origin).
    public func layoutPoint(fromWindow point: NSPoint) -> MUIPoint {
        let local = convert(point, from: nil)
        return MUIPoint(x: Float(local.x), y: Float(bounds.height - local.y))
    }

    /// Layout space → view coordinates (for anchoring AppKit menus/popovers).
    public func viewPoint(_ point: MUIPoint) -> NSPoint {
        NSPoint(x: CGFloat(point.x), y: bounds.height - CGFloat(point.y))
    }

    /// A layout rect → view rect.
    public func viewRect(_ rect: MUIRect) -> NSRect {
        NSRect(x: CGFloat(rect.minX), y: bounds.height - CGFloat(rect.maxY),
               width: CGFloat(rect.width), height: CGFloat(rect.height))
    }

    open override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        updateContentScale()
    }

    open override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        updateContentScale()
    }

    open override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        needsDisplay = true
    }

    private func updateContentScale() {
        let scale = Float(window?.backingScaleFactor ?? 2)
        if renderer.contentScale != scale {
            renderer.contentScale = scale
        }
        needsDisplay = true
    }

    // MARK: - Mouse

    open override var acceptsFirstResponder: Bool { true }

    open override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    open override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas where area.owner === self { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(
            rect: .zero,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self, userInfo: nil))
    }

    open override func mouseMoved(with event: NSEvent) {
        sendPointer(.pointerMoved(layoutPoint(fromWindow: event.locationInWindow)))
    }

    open override func mouseDragged(with event: NSEvent) {
        sendPointer(.pointerMoved(layoutPoint(fromWindow: event.locationInWindow)))
    }

    open override func mouseExited(with event: NSEvent) {
        guard focus.hoveredID != nil else { return }
        focus.pointerExited()
        needsDisplay = true
    }

    open override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        let point = layoutPoint(fromWindow: event.locationInWindow)
        if onPointerDown?(point) == true {
            clickConsumed = true
            needsDisplay = true
            return
        }
        focus.send(.pointerDown(point))
        needsDisplay = true
    }

    open override func mouseUp(with event: NSEvent) {
        if clickConsumed {
            clickConsumed = false
            return
        }
        focus.send(.pointerUp(layoutPoint(fromWindow: event.locationInWindow)))
        needsDisplay = true
    }

    /// The current click was taken by `onPointerDown`.
    private var clickConsumed = false

    open override func scrollWheel(with event: NSEvent) {
        var delta = Float(event.scrollingDeltaY)
        if !event.hasPreciseScrollingDeltas { delta *= lineScrollAmount }
        let point = layoutPoint(fromWindow: event.locationInWindow)
        if renderer.scroll.scroll(by: -delta, at: point) {
            // Content moved under a still pointer: refresh hover too.
            focus.send(.pointerMoved(point))
            needsDisplay = true
        } else if delta != 0 {
            // No scroll view under the pointer: hand the delta to
            // focus-driven scrollers (MUIGrid drains `.scroll`).
            focus.send(.scroll(-delta))
            needsDisplay = true
        }
    }

    /// Redraws only when hover/press actually changed (mouse moves are frequent).
    private func sendPointer(_ event: MUIInputEvent) {
        let before = (focus.hoveredID, focus.pressedID)
        focus.send(event)
        if before.0 != focus.hoveredID || before.1 != focus.pressedID {
            needsDisplay = true
        }
    }

    // MARK: - Keyboard

    open override func keyDown(with event: NSEvent) {
        // An editing text field takes the keyboard first.
        if handleTextKey(event) { return }
        let input: MUIInputEvent?
        switch event.specialKey {
        case .upArrow?: input = .move(.up)
        case .downArrow?: input = .move(.down)
        case .leftArrow?: input = .move(.left)
        case .rightArrow?: input = .move(.right)
        case .carriageReturn?, .enter?: input = .confirm
        default:
            switch event.charactersIgnoringModifiers {
            case " ": input = .confirm
            case "\u{1b}": input = .cancel
            default: input = nil
            }
        }
        guard let input else {
            super.keyDown(with: event)
            return
        }
        focus.send(input)
        needsDisplay = true
    }

    // MARK: - File drops

    open override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        draggingUpdated(sender)
    }

    open override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard onFileDrop != nil, !fileURLs(from: sender).isEmpty else { return [] }
        onFileDragChange?(layoutPoint(fromWindow: sender.draggingLocation))
        return .copy
    }

    open override func draggingExited(_ sender: NSDraggingInfo?) {
        onFileDragChange?(nil)
    }

    open override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        onFileDragChange?(nil)
        let urls = fileURLs(from: sender)
        guard !urls.isEmpty else { return false }
        return onFileDrop?(urls, layoutPoint(fromWindow: sender.draggingLocation)) ?? false
    }

    private func fileURLs(from info: NSDraggingInfo) -> [URL] {
        info.draggingPasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    }
}
#endif
