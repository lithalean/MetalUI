//
//  MUIHostView+UIKit.swift
//  MetalUI
//
//  UIKit host for a whole-screen MetalUI interface (no SwiftUI) on iOS,
//  iPadOS, and tvOS — the counterpart of the AppKit MUIHostView. An MTKView
//  driving one MUIRenderer, laid out in points at the screen's scale, that
//  translates platform input into MetalUI input:
//
//    iOS / iPadOS
//      • tap            → pointerDown / pointerUp (activates on release)
//      • vertical drag  → scroll (scroll view under the finger, else
//                         `.scroll` for focus-driven scrollers like MUIGrid),
//                         with momentum after a flick
//      • pointer hover  → pointerMoved (trackpad / mouse)
//      • hardware keys  → arrows .move, Return/Space .confirm, Esc .cancel
//    tvOS (Siri Remote)
//      • swipes / d-pad clicks → .move
//      • Select         → .confirm
//      • Play/Pause     → .secondary
//      • Menu           → .cancel while `capturesMenuPress()` is true;
//                         otherwise the system handles it (exits to Home)
//
//  Drawing is on demand, exactly like the AppKit host: a frame is drawn
//  when observed state read by the scene changes, input changes state, the
//  renderer asks (animation, image load), or the view resizes.
//

#if os(iOS) || os(tvOS)
import UIKit
import MetalKit
import Observation

open class MUIHostView: MTKView {

    public let renderer: MUIRenderer
    public var focus: MUIFocusEngine { renderer.focus }

    /// The interface, rebuilt each frame from host state.
    public var scene: ((MUIContext) -> MUIScene)? {
        didSet { setNeedsDisplay() }
    }

    /// The view's safe-area insets in layout space (points). Read it while
    /// building the scene to keep content clear of bars / window controls.
    public var layoutSafeAreaInsets: MUIEdgeInsets {
        MUIEdgeInsets(top: Float(safeAreaInsets.top), leading: Float(safeAreaInsets.left),
                      bottom: Float(safeAreaInsets.bottom), trailing: Float(safeAreaInsets.right))
    }

    #if os(iOS)
    /// Hidden first responder that brings up the keyboard while a text
    /// field edits (MUIHostView+TextInput+UIKit.swift).
    lazy var textInputProxy = MUITextInputProxy()

    /// Called when a touch begins, before MetalUI sees it. Return true to
    /// consume the whole touch (e.g. a tap outside a modal panel closes it).
    public var onTouchDown: ((MUIPoint) -> Bool)?
    /// Finger travel (points) before a touch becomes a scroll drag.
    public var dragThreshold: CGFloat = 10
    #endif

    #if os(tvOS)
    /// Whether Menu should become `.cancel`. Return false at the top level
    /// so the system can take the app back to the Home screen.
    public var capturesMenuPress: () -> Bool = { false }
    /// Touch-surface travel (points) per focus step during a long swipe.
    /// A quick short swipe always moves one step.
    public var swipeStep: CGFloat = 340
    #endif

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
        backgroundColor = .black

        renderer.sceneProvider = { [weak self] context in
            guard let self, let scene = self.scene else { return MUIScene() }
            return withObservationTracking {
                scene(context)
            } onChange: { [weak self] in
                DispatchQueue.main.async { self?.setNeedsDisplay() }
            }
        }
        renderer.onNeedsRedraw = { [weak self] in self?.setNeedsDisplay() }

        #if os(iOS)
        isMultipleTouchEnabled = false
        addGestureRecognizer(UIHoverGestureRecognizer(target: self, action: #selector(hover(_:))))
        #endif

        #if os(tvOS)
        // Siri Remote touch surface: a pan steps focus as the finger travels
        // (long swipes glide across several items; short flicks move one)
        let pan = UIPanGestureRecognizer(target: self, action: #selector(pan(_:)))
        pan.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.indirect.rawValue)]
        addGestureRecognizer(pan)
        #endif
    }

    public required init(coder: NSCoder) {
        fatalError("MUIHostView is created in code")
    }

    // MARK: - Geometry

    /// View coordinates → layout space (points, top-left origin — the same).
    public func layoutPoint(_ point: CGPoint) -> MUIPoint {
        MUIPoint(x: Float(point.x), y: Float(point.y))
    }

    /// A layout rect → view rect (for anchoring UIKit popovers).
    public func viewRect(_ rect: MUIRect) -> CGRect {
        CGRect(x: CGFloat(rect.minX), y: CGFloat(rect.minY),
               width: CGFloat(rect.width), height: CGFloat(rect.height))
    }

    open override func didMoveToWindow() {
        super.didMoveToWindow()
        updateContentScale()
    }

    open override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        updateContentScale()
    }

    open override func layoutSubviews() {
        super.layoutSubviews()
        setNeedsDisplay()
    }

    open override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        setNeedsDisplay()
    }

    private func updateContentScale() {
        let scale = traitCollection.displayScale > 0 ? traitCollection.displayScale : 2
        if contentScaleFactor != scale { contentScaleFactor = scale }
        if renderer.contentScale != Float(scale) { renderer.contentScale = Float(scale) }
        setNeedsDisplay()
    }

    // MARK: - Scrolling

    /// Scrolls whatever is under `point` by `delta` layout units (positive
    /// reveals content below). Returns whether a scroll view took it.
    @discardableResult
    private func scroll(by delta: Float, at point: MUIPoint) -> Bool {
        guard delta != 0 else { return false }
        if renderer.scroll.scroll(by: delta, at: point) {
            setNeedsDisplay()
            return true
        }
        focus.send(.scroll(delta))
        setNeedsDisplay()
        return false
    }

    // MARK: - Touch (iOS / iPadOS)

    #if os(iOS)
    private enum TouchPhase {
        case idle
        case consumed
        case pressing(start: CGPoint)
        case dragging(anchor: MUIPoint, lastY: CGFloat, lastTime: CFTimeInterval)
    }

    private var touchPhase: TouchPhase = .idle
    private var momentum: (link: CADisplayLink, velocity: Float, anchor: MUIPoint)?

    open override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first else { return }
        stopMomentum()
        let location = touch.location(in: self)
        let point = layoutPoint(location)
        if onTouchDown?(point) == true {
            touchPhase = .consumed
            setNeedsDisplay()
            return
        }
        touchPhase = .pressing(start: location)
        focus.send(.pointerDown(point))
        setNeedsDisplay()
    }

    open override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first else { return }
        let location = touch.location(in: self)
        switch touchPhase {
        case .pressing(let start):
            guard hypot(location.x - start.x, location.y - start.y) > dragThreshold else { return }
            // The touch is a drag now: drop the press so nothing activates
            focus.cancelPress()
            touchPhase = .dragging(anchor: layoutPoint(start), lastY: location.y,
                                   lastTime: touch.timestamp)
            scroll(by: Float(start.y - location.y), at: layoutPoint(start))
        case .dragging(let anchor, let lastY, let lastTime):
            let delta = Float(lastY - location.y)
            scroll(by: delta, at: anchor)
            let dt = Float(max(touch.timestamp - lastTime, 1.0 / 240))
            // Smoothed velocity (points / second) for the flick
            momentumVelocity = momentumVelocity * 0.2 + (delta / dt) * 0.8
            touchPhase = .dragging(anchor: anchor, lastY: location.y, lastTime: touch.timestamp)
        case .idle, .consumed:
            break
        }
    }

    /// Velocity tracked during a drag (kept outside `momentum` until release).
    private var momentumVelocity: Float = 0

    open override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first else { return }
        switch touchPhase {
        case .pressing:
            focus.send(.pointerUp(layoutPoint(touch.location(in: self))))
            syncTextInput()   // a tap may have started or ended editing
        case .dragging(let anchor, _, let lastTime):
            // Only flick if the finger was still moving when it lifted
            if touch.timestamp - lastTime < 0.08, abs(momentumVelocity) > 200 {
                startMomentum(velocity: momentumVelocity, anchor: anchor)
            }
        case .idle, .consumed:
            break
        }
        touchPhase = .idle
        momentumVelocity = 0
        setNeedsDisplay()
    }

    open override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        focus.cancelPress()
        touchPhase = .idle
        momentumVelocity = 0
        setNeedsDisplay()
    }

    private func startMomentum(velocity: Float, anchor: MUIPoint) {
        let link = CADisplayLink(target: self, selector: #selector(stepMomentum(_:)))
        link.add(to: .main, forMode: .common)
        momentum = (link, velocity, anchor)
    }

    private func stopMomentum() {
        momentum?.link.invalidate()
        momentum = nil
    }

    @objc private func stepMomentum(_ link: CADisplayLink) {
        guard var state = momentum else { return }
        let dt = Float(max(link.targetTimestamp - link.timestamp, 1.0 / 120))
        scroll(by: state.velocity * dt, at: state.anchor)
        // UIScrollView-like deceleration (~0.998 per millisecond)
        state.velocity *= pow(0.998, dt * 1000)
        if abs(state.velocity) < 20 {
            stopMomentum()
        } else {
            momentum = state
        }
    }

    @objc private func hover(_ recognizer: UIHoverGestureRecognizer) {
        switch recognizer.state {
        case .began, .changed:
            let before = (focus.hoveredID, focus.pressedID)
            focus.send(.pointerMoved(layoutPoint(recognizer.location(in: self))))
            if before.0 != focus.hoveredID || before.1 != focus.pressedID { setNeedsDisplay() }
        default:
            guard focus.hoveredID != nil else { return }
            focus.pointerExited()
            setNeedsDisplay()
        }
    }
    #endif

    // MARK: - Focus + presses

    open override var canBecomeFirstResponder: Bool { true }

    #if os(tvOS)
    open override var canBecomeFocused: Bool { true }

    /// Translation not yet turned into steps, and steps sent this gesture.
    private var panRemainder: CGPoint = .zero
    private var panSteps = 0
    /// The axis a gesture locked onto (first step decides), so a diagonal
    /// drift doesn't zig-zag focus.
    private var panAxisIsHorizontal: Bool?
    private var lastPanTranslation: CGPoint = .zero

    @objc private func pan(_ recognizer: UIPanGestureRecognizer) {
        let translation = recognizer.translation(in: self)
        switch recognizer.state {
        case .began:
            panRemainder = .zero
            panSteps = 0
            panAxisIsHorizontal = nil
            lastPanTranslation = translation
        case .changed:
            panRemainder.x += translation.x - lastPanTranslation.x
            panRemainder.y += translation.y - lastPanTranslation.y
            lastPanTranslation = translation
            let horizontal = panAxisIsHorizontal ?? (abs(panRemainder.x) >= abs(panRemainder.y))
            let along = horizontal ? panRemainder.x : panRemainder.y
            if abs(along) >= swipeStep {
                panAxisIsHorizontal = horizontal
                step(horizontal: horizontal, positive: along > 0)
                if horizontal { panRemainder.x -= along > 0 ? swipeStep : -swipeStep; panRemainder.y = 0 }
                else { panRemainder.y -= along > 0 ? swipeStep : -swipeStep; panRemainder.x = 0 }
            }
        case .ended:
            // A short flick that never reached a full step still moves once
            guard panSteps == 0 else { break }
            let velocity = recognizer.velocity(in: self)
            let horizontal = abs(translation.x) + abs(velocity.x) * 0.1 >= abs(translation.y) + abs(velocity.y) * 0.1
            let distance = horizontal ? translation.x : translation.y
            let speed = horizontal ? velocity.x : velocity.y
            if abs(distance) > 60 || abs(speed) > 700 {
                step(horizontal: horizontal, positive: (abs(distance) > 60 ? distance : speed) > 0)
            }
        default:
            break
        }
    }

    private func step(horizontal: Bool, positive: Bool) {
        panSteps += 1
        if horizontal {
            send(.move(positive ? .right : .left))
        } else {
            send(.move(positive ? .down : .up))
        }
    }
    #endif

    /// Presses this view turned into MetalUI input (so the matching
    /// ended/cancelled phases aren't forwarded to the system either).
    private var handledPresses: Set<UIPress> = []

    open override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        var unhandled: Set<UIPress> = []
        for press in presses {
            if let input = input(for: press) {
                handledPresses.insert(press)
                // Directions act on press-down (and key repeat); buttons on release
                if case .move = input { send(input) }
            } else {
                unhandled.insert(press)
            }
        }
        if !unhandled.isEmpty { super.pressesBegan(unhandled, with: event) }
    }

    open override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        var unhandled: Set<UIPress> = []
        for press in presses {
            if handledPresses.remove(press) != nil {
                if let input = input(for: press) {
                    if case .move = input {} else { send(input) }
                }
            } else {
                unhandled.insert(press)
            }
        }
        if !unhandled.isEmpty { super.pressesEnded(unhandled, with: event) }
    }

    open override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        var unhandled: Set<UIPress> = []
        for press in presses where handledPresses.remove(press) == nil {
            unhandled.insert(press)
        }
        if !unhandled.isEmpty { super.pressesCancelled(unhandled, with: event) }
    }

    private func input(for press: UIPress) -> MUIInputEvent? {
        switch press.type {
        case .upArrow: return .move(.up)
        case .downArrow: return .move(.down)
        case .leftArrow: return .move(.left)
        case .rightArrow: return .move(.right)
        case .select: return .confirm
        case .playPause: return .secondary
        case .menu:
            #if os(tvOS)
            return capturesMenuPress() ? .cancel : nil
            #else
            return nil
            #endif
        default:
            break
        }
        #if os(iOS)
        // Hardware keyboard on iPad
        switch press.key?.keyCode {
        case .keyboardUpArrow?: return .move(.up)
        case .keyboardDownArrow?: return .move(.down)
        case .keyboardLeftArrow?: return .move(.left)
        case .keyboardRightArrow?: return .move(.right)
        case .keyboardReturnOrEnter?, .keypadEnter?, .keyboardSpacebar?: return .confirm
        case .keyboardEscape?: return .cancel
        default: return nil
        }
        #else
        return nil
        #endif
    }

    private func send(_ event: MUIInputEvent) {
        focus.send(event)
        #if os(iOS)
        syncTextInput()
        #endif
        setNeedsDisplay()
    }
}
#endif
