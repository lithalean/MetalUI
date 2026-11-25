//
//  MUIFocus.swift
//  MetalUI
//
//  Focus engine: maintains the focused MUIID, resolves .move events
//  against the laid-out focusable rects (spatial navigation), handles
//  pointer hit-testing in the same top-left layout space, and reports
//  activations back to the host (design doc §11).
//
//  Lifecycle per frame (driven by MUIRenderer): beginFrame() → widgets
//  register their focusable rects during emit → endFrame() commits the set.
//  Input events arriving between frames resolve against the last committed
//  layout — correct, because that's the layout on screen.
//

public final class MUIFocusEngine: MUIInputHost {

    // MARK: - Host callbacks

    /// The focused widget was activated (confirm press or pointer tap).
    public var onActivate: ((MUIID) -> Void)?
    /// B / back.
    public var onCancel: (() -> Void)?
    /// Events the focus engine doesn't own: secondary/tertiary,
    /// categoryNext/Previous, scroll. The host routes these to its state.
    public var onUnhandled: ((MUIInputEvent) -> Void)?
    /// Focus moved (gamepad nav or pointer hover) — for tick sounds etc.
    public var onFocusChange: ((MUIID?) -> Void)?

    // MARK: - State

    public private(set) var focusedID: MUIID?

    private var focusables: [(id: MUIID, frame: MUIRect)] = []
    private var pending: [(id: MUIID, frame: MUIRect)] = []
    private var pressedID: MUIID?
    /// `.scroll` deltas accumulated since the last consumeScroll() — a
    /// scrolling widget (MUIGrid) drains them while emitting.
    private var pendingScroll: Float = 0

    public init() {}

    // MARK: - Host control

    /// Moves focus programmatically (e.g. to an overlay's primary button
    /// when it opens). The target may register later this frame; if it
    /// never does, endFrame falls back to the first focusable.
    public func focus(_ id: MUIID?) {
        setFocus(id)
    }

    /// Returns and clears the accumulated scroll delta (layout units,
    /// positive = content moves up / reveals what's below).
    public func consumeScroll() -> Float {
        defer { pendingScroll = 0 }
        return pendingScroll
    }

    // MARK: - Frame lifecycle (called by the renderer)

    public func beginFrame() {
        pending.removeAll(keepingCapacity: true)
    }

    /// Widgets call this while emitting to declare a focusable region.
    /// Registration order is the fallback focus order.
    public func register(id: MUIID, frame: MUIRect) {
        pending.append((id, frame))
    }

    public func endFrame() {
        focusables = pending
        // Keep focus valid: if the focused widget disappeared (or nothing
        // was focused yet), fall to the first focusable so gamepad nav
        // always has a starting point.
        if focusedID == nil || frame(of: focusedID!) == nil {
            setFocus(focusables.first?.id)
        }
    }

    // MARK: - Queries (widgets read these while emitting)

    public func isFocused(_ id: MUIID) -> Bool {
        focusedID == id
    }

    public func frame(of id: MUIID) -> MUIRect? {
        focusables.first(where: { $0.id == id })?.frame
    }

    // MARK: - Input (MUIInputHost)

    public func send(_ event: MUIInputEvent) {
        switch event {
        case .move(let direction):
            move(direction)

        case .confirm:
            if let focusedID { onActivate?(focusedID) }

        case .cancel:
            onCancel?()

        case .pointerMoved(let point):
            // Hover focuses; leaving a focusable does NOT clear focus
            // (gamepad focus persists alongside touch).
            if let hit = hitTest(point) { setFocus(hit) }

        case .pointerDown(let point):
            pressedID = hitTest(point)
            if let pressedID { setFocus(pressedID) }

        case .pointerUp(let point):
            let released = hitTest(point)
            if let pressedID, pressedID == released {
                onActivate?(pressedID)
            }
            pressedID = nil

        case .scroll(let delta):
            pendingScroll += delta
            onUnhandled?(event)

        case .secondary, .tertiary, .categoryNext, .categoryPrevious:
            onUnhandled?(event)
        }
    }

    // MARK: - Spatial navigation

    private func move(_ direction: MUIDirection) {
        guard let focusedID, let from = frame(of: focusedID) else {
            setFocus(focusables.first?.id)
            return
        }

        // Candidates inside the 45° cone of the direction always beat ones
        // outside it — otherwise a neighbor slightly right of center in the
        // row below outscores the tab directly to the right.
        var best: (id: MUIID, inCone: Bool, score: Float)?
        for candidate in focusables where candidate.id != focusedID {
            let dx = candidate.frame.midX - from.midX
            let dy = candidate.frame.midY - from.midY   // +Y down

            let primary: Float
            let orthogonal: Float
            switch direction {
            case .right: primary = dx;  orthogonal = dy
            case .left:  primary = -dx; orthogonal = dy
            case .down:  primary = dy;  orthogonal = dx
            case .up:    primary = -dy; orthogonal = dx
            }
            // Must actually lie in the requested direction
            guard primary > 0.5 else { continue }
            // Prefer aligned neighbors: orthogonal offset is penalized
            let score = primary + 2.5 * abs(orthogonal)
            let inCone = primary >= abs(orthogonal)
            if let current = best {
                if (inCone && !current.inCone) || (inCone == current.inCone && score < current.score) {
                    best = (candidate.id, inCone, score)
                }
            } else {
                best = (candidate.id, inCone, score)
            }
        }

        if let best { setFocus(best.id) }
        // No candidate in that direction: keep focus (edge of the layout).
    }

    private func hitTest(_ point: MUIPoint) -> MUIID? {
        // Last registered wins — later registrations draw on top
        focusables.last(where: { $0.frame.contains(point) })?.id
    }

    private func setFocus(_ id: MUIID?) {
        guard focusedID != id else { return }
        focusedID = id
        onFocusChange?(id)
    }
}
