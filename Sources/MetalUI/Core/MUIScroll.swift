//
//  MUIScroll.swift
//  MetalUI
//
//  Retained vertical scroll offsets for scroll views (MUIScrollView), plus
//  routing of injected scroll deltas to the scroll view under the pointer.
//
//  Lifecycle mirrors MUIFocusEngine: beginFrame() → scroll views register
//  their viewport while emitting (getting back their clamped offset) and
//  report their content height → endFrame() commits the regions. Scroll
//  events between frames resolve against the committed regions, i.e. what
//  is on screen. Offsets of scroll views that stop being emitted are
//  dropped, so a pane that is shown again starts at the top.
//

public final class MUIScrollEngine {

    private var offsets: [MUIID: Float] = [:]
    private var contentHeights: [MUIID: Float] = [:]
    private var regions: [(id: MUIID, frame: MUIRect)] = []
    private var pending: [(id: MUIID, frame: MUIRect)] = []

    public init() {}

    // MARK: - Frame lifecycle (called by the renderer)

    public func beginFrame() {
        pending.removeAll(keepingCapacity: true)
    }

    public func endFrame() {
        regions = pending
        let live = Set(pending.map(\.id))
        offsets = offsets.filter { live.contains($0.key) }
        contentHeights = contentHeights.filter { live.contains($0.key) }
    }

    // MARK: - Scroll views (while emitting)

    /// Registers `viewport` as a scroll region for this frame and returns
    /// its current offset, clamped to the last reported content height.
    public func offset(for id: MUIID, viewport: MUIRect) -> Float {
        pending.append((id, viewport))
        let clamped = clamp(offsets[id] ?? 0, id: id, viewportHeight: viewport.height)
        offsets[id] = clamped
        return clamped
    }

    /// Records the content height measured this frame. Returns true when the
    /// offset had to be pulled back (content shrank), meaning the frame just
    /// drawn is stale and the host should redraw.
    @discardableResult
    public func setContentHeight(_ height: Float, for id: MUIID, viewportHeight: Float) -> Bool {
        contentHeights[id] = height
        let current = offsets[id] ?? 0
        let clamped = clamp(current, id: id, viewportHeight: viewportHeight)
        offsets[id] = clamped
        return clamped != current
    }

    // MARK: - Input

    /// Scrolls the innermost scroll view under `point` by `delta` layout
    /// units (positive moves the content up, revealing what's below).
    /// Returns whether anything moved.
    @discardableResult
    public func scroll(by delta: Float, at point: MUIPoint) -> Bool {
        guard let region = regions.last(where: { $0.frame.contains(point) }) else { return false }
        let current = offsets[region.id] ?? 0
        let next = clamp(current + delta, id: region.id, viewportHeight: region.frame.height)
        guard next != current else { return false }
        offsets[region.id] = next
        return true
    }

    public func scroll(_ id: MUIID, to offset: Float) {
        offsets[id] = max(0, offset)
    }

    public func currentOffset(_ id: MUIID) -> Float? {
        offsets[id]
    }

    private func clamp(_ offset: Float, id: MUIID, viewportHeight: Float) -> Float {
        let maxOffset = max(0, (contentHeights[id] ?? 0) - viewportHeight)
        return min(max(offset, 0), maxOffset)
    }
}
