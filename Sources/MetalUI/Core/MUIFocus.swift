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
    /// categoryNext/Previous, scroll, and moves / confirm while nothing is
    /// focusable.
    /// The host routes these to its state.
    public var onUnhandled: ((MUIInputEvent) -> Void)?
    /// Focus moved (gamepad nav or pointer hover) — for tick sounds etc.
    public var onFocusChange: ((MUIID?) -> Void)?
    /// A text field started (id) or stopped (nil) editing — hosts show or
    /// hide a software keyboard.
    public var onEditingChange: ((MUIID?) -> Void)?

    // MARK: - State

    public private(set) var focusedID: MUIID?
    /// The focusable under the pointer (nil when the pointer is over nothing
    /// focusable or outside the view). Desktop hover highlight.
    public private(set) var hoveredID: MUIID?
    /// The focusable a pointer press started on, until release.
    public private(set) var pressedID: MUIID?
    /// True after directional/keyboard navigation, false after pointer
    /// input — widgets draw a focus ring only while it's true.
    public private(set) var focusVisible = false

    private var focusables: [(id: MUIID, frame: MUIRect)] = []
    private var pending: [(id: MUIID, frame: MUIRect)] = []
    private var actions: [MUIID: () -> Void] = [:]
    private var pendingActions: [MUIID: () -> Void] = [:]
    private var clipStack: [MUIRect] = []
    /// Registered while fully clipped (`keepsWhenClipped`): reachable by
    /// directional navigation, never by the pointer.
    private var hidden: Set<MUIID> = []
    private var pendingHidden: Set<MUIID> = []
    /// `.scroll` deltas accumulated since the last `consumeScroll()`.
    private var pendingScroll: Float = 0
    /// Text fields on screen and their edit handlers.
    private var textHandlers: [MUIID: (MUITextEditCommand) -> Void] = [:]
    private var pendingTextHandlers: [MUIID: (MUITextEditCommand) -> Void] = [:]
    private var selectionProviders: [MUIID: () -> String] = [:]
    private var pendingSelectionProviders: [MUIID: () -> String] = [:]

    /// The text field receiving keyboard input, if any. Editing starts when
    /// a text field is activated and ends on submit/cancel, when focus or a
    /// click goes elsewhere, or when the field leaves the screen.
    public private(set) var editingID: MUIID?

    /// Hosts route key presses to `sendText` instead of navigation while true.
    public var wantsTextInput: Bool {
        editingID.map { textHandlers[$0] != nil } ?? false
    }

    public init() {}

    /// Moves focus programmatically (e.g. into a modal overlay when it
    /// opens, and back to the item that opened it when it closes). An id
    /// that isn't on screen next frame falls back to the first focusable.
    public func focus(_ id: MUIID?) {
        setFocus(id)
    }

    // MARK: - Frame lifecycle (called by the renderer)

    public func beginFrame() {
        pending.removeAll(keepingCapacity: true)
        pendingActions.removeAll(keepingCapacity: true)
        pendingHidden.removeAll(keepingCapacity: true)
        pendingTextHandlers.removeAll(keepingCapacity: true)
        pendingSelectionProviders.removeAll(keepingCapacity: true)
        clipStack.removeAll()
    }

    /// Widgets call this while emitting to declare a focusable region.
    /// Registration order is the fallback focus order. Inside a clip
    /// (`pushClip`) the frame is cut to the visible part; fully clipped
    /// regions are not registered, so scrolled-away rows can't be hit.
    public func register(id: MUIID, frame: MUIRect) {
        register(id: id, frame: frame, keepsWhenClipped: false)
    }

    /// Like `register(id:frame:)`, but with `keepsWhenClipped` a region
    /// that is fully clipped (scrolled out of view) still takes part in
    /// directional navigation at its real frame, so a d-pad move can reach
    /// it and the host can scroll it back into view. It is never
    /// hit-tested by the pointer while clipped.
    public func register(id: MUIID, frame: MUIRect, keepsWhenClipped: Bool) {
        var visible = frame
        if let clip = clipStack.last {
            let minX = max(frame.minX, clip.minX), maxX = min(frame.maxX, clip.maxX)
            let minY = max(frame.minY, clip.minY), maxY = min(frame.maxY, clip.maxY)
            if maxX > minX, maxY > minY {
                visible = MUIRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
            } else if keepsWhenClipped {
                pendingHidden.insert(id)
            } else {
                return
            }
        }
        pending.append((id, visible))
    }

    /// Registers a focusable with its own action, run when it's activated
    /// (confirm while focused, or a pointer tap) before `onActivate`.
    public func register(id: MUIID, frame: MUIRect, onActivate action: @escaping () -> Void) {
        register(id: id, frame: frame)
        pendingActions[id] = action
    }

    /// Registers a text field. Activating it (confirm, tap, click) starts
    /// editing; while editing, `sendText` delivers commands to `handler`.
    /// `selectedText` lets hosts implement Copy / Cut.
    public func register(id: MUIID, frame: MUIRect,
                         textInput handler: @escaping (MUITextEditCommand) -> Void,
                         selectedText: (() -> String)? = nil) {
        register(id: id, frame: frame)
        pendingTextHandlers[id] = handler
        if let selectedText { pendingSelectionProviders[id] = selectedText }
    }

    /// The edited field's selected text (for Copy / Cut), if any.
    public var editingSelectedText: String? {
        editingID.flatMap { selectionProviders[$0]?() }
    }

    /// Starts editing a registered text field (also focuses it).
    public func beginEditing(_ id: MUIID) {
        setFocus(id)
        guard editingID != id else { return }
        editingID = id
        onEditingChange?(id)
    }

    public func endEditing() {
        guard editingID != nil else { return }
        editingID = nil
        onEditingChange?(nil)
    }

    /// Delivers a text command to the field being edited. Returns false
    /// (and does nothing) when no field is editing.
    @discardableResult
    public func sendText(_ command: MUITextEditCommand) -> Bool {
        guard let editingID, let handler = textHandlers[editingID] else { return false }
        handler(command)
        return true
    }

    /// Clips subsequent registrations to `rect` (intersected with any outer
    /// clip) until the matching `popClip`. Scroll views use this alongside
    /// the draw list's clip.
    public func pushClip(_ rect: MUIRect) {
        if let outer = clipStack.last {
            let minX = max(rect.minX, outer.minX), maxX = min(rect.maxX, outer.maxX)
            let minY = max(rect.minY, outer.minY), maxY = min(rect.maxY, outer.maxY)
            clipStack.append(MUIRect(x: minX, y: minY, width: max(0, maxX - minX), height: max(0, maxY - minY)))
        } else {
            clipStack.append(rect)
        }
    }

    public func popClip() {
        _ = clipStack.popLast()
    }

    public func endFrame() {
        focusables = pending
        actions = pendingActions
        hidden = pendingHidden
        textHandlers = pendingTextHandlers
        selectionProviders = pendingSelectionProviders
        if let editingID, textHandlers[editingID] == nil { endEditing() }
        if let hoveredID, frame(of: hoveredID) == nil { self.hoveredID = nil }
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

    public func isHovered(_ id: MUIID) -> Bool {
        hoveredID == id
    }

    /// Pressed and still under the pointer (the "button held down" look).
    public func isPressed(_ id: MUIID) -> Bool {
        pressedID == id && hoveredID == id
    }

    /// The pointer left the view: clears hover (focus is kept).
    public func pointerExited() {
        hoveredID = nil
    }

    /// Abandons the current press without activating it — a touch that
    /// turned into a scroll drag, or a cancelled touch.
    public func cancelPress() {
        pressedID = nil
    }

    public func frame(of id: MUIID) -> MUIRect? {
        focusables.first(where: { $0.id == id })?.frame
    }

    /// Returns the `.scroll` delta accumulated since the last call and
    /// resets it. Scrolling widgets (MUIGrid) drain this while emitting.
    public func consumeScroll() -> Float {
        defer { pendingScroll = 0 }
        return pendingScroll
    }

    // MARK: - Input (MUIInputHost)

    public func send(_ event: MUIInputEvent) {
        switch event {
        case .move(let direction):
            focusVisible = true
            move(direction)

        case .confirm:
            if let focusedID {
                activate(focusedID)
            } else if focusables.isEmpty {
                // Nothing focusable: the host owns select (e.g. a cursor
                // clicking full-screen content).
                onUnhandled?(event)
            }

        case .cancel:
            onCancel?()

        case .pointerMoved(let point):
            // Hover focuses; leaving a focusable does NOT clear focus
            // (gamepad focus persists alongside touch).
            let hit = hitTest(point)
            hoveredID = hit
            if let hit { setFocus(hit) }

        case .pointerDown(let point):
            focusVisible = false
            pressedID = hitTest(point)
            hoveredID = pressedID
            // A click anywhere but the edited field ends editing.
            if let editingID, pressedID != editingID { endEditing() }
            if let pressedID { setFocus(pressedID) }

        case .pointerUp(let point):
            let released = hitTest(point)
            hoveredID = released
            if let pressedID, pressedID == released {
                activate(pressedID)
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
        // Nothing focusable on screen: the host owns directional input
        // (e.g. scrolling full-screen content with a remote).
        guard !focusables.isEmpty else {
            onUnhandled?(.move(direction))
            return
        }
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

    private func activate(_ id: MUIID) {
        if textHandlers[id] != nil { beginEditing(id) }
        actions[id]?()
        onActivate?(id)
    }

    private func hitTest(_ point: MUIPoint) -> MUIID? {
        // Last registered wins — later registrations draw on top. Regions
        // kept while clipped away aren't on screen, so they can't be hit.
        focusables.last(where: { !hidden.contains($0.id) && $0.frame.contains(point) })?.id
    }

    private func setFocus(_ id: MUIID?) {
        guard focusedID != id else { return }
        focusedID = id
        // Focus leaving the edited field ends editing.
        if let editingID, editingID != id { endEditing() }
        onFocusChange?(id)
    }
}
