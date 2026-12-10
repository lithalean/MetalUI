//
//  MUIGrid.swift
//  MetalUI
//
//  Scrolling slot grid with injected cell content (design doc §8: MetalUI
//  owns the frame, scroll, focus, and layout; the host owns what's in a
//  cell). A one-column grid is a list.
//
//  Scrolling: vertical, retained in the store under (grid id, "scroll").
//  The grid follows focus — when the focused cell changes and its row is
//  outside the padded viewport, the scroll target moves just enough to
//  reveal it (springing there). Pointer/touch drags arrive as `.scroll`
//  events on the focus engine; an `acceptsScroll` grid drains them and
//  moves 1:1 with the finger.
//
//  Focus: every cell in the visible rows (plus one row either side, so
//  d-pad moves can step off-screen and pull the scroll along) registers
//  with the focus engine under the host-supplied item id. Each cell also
//  gets an animated 0…1 `focus` amount for lift/glow effects.
//

public struct MUIGridCell {
    public let index: Int
    public let id: MUIID
    /// On-screen (scrolled) cell rect, unscaled.
    public let frame: MUIRect
    public let isFocused: Bool
    /// Animated focus amount: 0 = resting, 1 = fully focused.
    public let focus: Float
}

public struct MUIGrid: MUIWidget {

    public let id: MUIID
    /// The visible grid viewport (and clip rect).
    public var frame: MUIRect
    /// One stable id per item — these are the focus ids.
    public var itemIDs: [MUIID]
    public var columns: Int
    public var cellSize: MUISize
    /// width = gap between columns, height = gap between rows.
    public var spacing: MUISize
    /// Content padding inside `frame`; scroll-to-focus keeps the focused
    /// row inside it (leave room for focus lift).
    public var insets: MUIEdgeInsets
    /// Space kept above / below the focused row when scrolling it into
    /// view. nil = `insets` (the original behavior). Set it when `insets.top`
    /// holds other content (a shelf scrolled with the grid), which would
    /// otherwise push a focused row far down the viewport.
    public var revealPadding: MUIEdgeInsets?
    /// false = cells don't register focus (e.g. under a modal overlay).
    public var isInteractive: Bool
    /// Drain the focus engine's pointer `.scroll` deltas.
    public var acceptsScroll: Bool
    public var clips: Bool
    public var focusCurve: MUIAnimationCurve
    public var scrollCurve: MUIAnimationCurve
    public var cell: (MUIGridCell, inout MUIDrawList, MUIContext) -> Void

    public init(id: MUIID, frame: MUIRect, itemIDs: [MUIID], columns: Int,
                cellSize: MUISize, spacing: MUISize, insets: MUIEdgeInsets = .zero,
                revealPadding: MUIEdgeInsets? = nil,
                isInteractive: Bool = true, acceptsScroll: Bool = true, clips: Bool = true,
                focusCurve: MUIAnimationCurve = .spring(response: 0.25, damping: 0.85),
                scrollCurve: MUIAnimationCurve = .spring(response: 0.4, damping: 1),
                cell: @escaping (MUIGridCell, inout MUIDrawList, MUIContext) -> Void) {
        self.id = id
        self.frame = frame
        self.itemIDs = itemIDs
        self.columns = max(1, columns)
        self.cellSize = cellSize
        self.spacing = spacing
        self.insets = insets
        self.revealPadding = revealPadding
        self.isInteractive = isInteractive
        self.acceptsScroll = acceptsScroll
        self.clips = clips
        self.focusCurve = focusCurve
        self.scrollCurve = scrollCurve
        self.cell = cell
    }

    /// Columns of `cellWidth` (separated by `spacing`) that fit in `width`.
    public static func columns(fitting width: Float, cellWidth: Float, spacing: Float) -> Int {
        guard cellWidth > 0 else { return 1 }
        return max(1, Int((width + spacing) / (cellWidth + spacing)))
    }

    /// Total content height for `count` items (scroll extent).
    public var contentHeight: Float {
        let rows = (itemIDs.count + columns - 1) / columns
        guard rows > 0 else { return insets.top + insets.bottom }
        return insets.top + Float(rows) * cellSize.height
            + Float(rows - 1) * spacing.height + insets.bottom
    }

    public func emit(into list: inout MUIDrawList, context: MUIContext) {
        guard !itemIDs.isEmpty else { return }
        let store = context.store
        let rowStride = cellSize.height + spacing.height
        let rowCount = (itemIDs.count + columns - 1) / columns
        let maxScroll = max(0, contentHeight - frame.height)

        var target = store.targetValue(id, "scroll") ?? 0

        // 1. Touch/pointer drag: move 1:1, no spring
        if acceptsScroll {
            let delta = context.focus.consumeScroll()
            if delta != 0 {
                let current = store.currentValue(id, "scroll") ?? target
                target = min(max(current + delta, 0), maxScroll)
                store.snap(id, "scroll", to: target)
            }
        }

        // 2. Follow focus, only when it moves to a different cell (so a
        //    drag isn't snapped back to a focused cell scrolled off-screen)
        let focusedIndex = context.focus.focusedID.flatMap { itemIDs.firstIndex(of: $0) }
        let lastFocused = store.targetValue(id, "focusIndex") ?? -1
        if let focusedIndex, Float(focusedIndex) != lastFocused {
            let row = focusedIndex / columns
            let top = insets.top + Float(row) * rowStride
            let bottom = top + cellSize.height
            let pad = revealPadding ?? insets
            if top - pad.top < target {
                target = top - pad.top
            } else if bottom + pad.bottom > target + frame.height {
                target = bottom + pad.bottom - frame.height
            }
        }
        _ = store.animate(id, "focusIndex", to: Float(focusedIndex ?? -1), curve: .instant)

        target = min(max(target, 0), maxScroll)
        let scroll = store.animate(id, "scroll", to: target, curve: scrollCurve)

        // 3. Rows on screen (+1 either side for focus stepping)
        let firstVisible = Int(((scroll - insets.top - cellSize.height) / rowStride).rounded(.up))
        let lastVisible = Int(((scroll - insets.top + frame.height) / rowStride).rounded(.down))
        let firstRow = max(0, firstVisible - 1)
        let lastRow = min(rowCount - 1, lastVisible + 1)
        guard firstRow <= lastRow else { return }

        if clips { list.pushClip(frame) }
        for row in firstRow...lastRow {
            let y = frame.minY + insets.top + Float(row) * rowStride - scroll
            for column in 0..<columns {
                let index = row * columns + column
                guard index < itemIDs.count else { break }
                let itemID = itemIDs[index]
                let x = frame.minX + insets.leading + Float(column) * (cellSize.width + spacing.width)
                let cellFrame = MUIRect(x: x, y: y, width: cellSize.width, height: cellSize.height)

                if isInteractive {
                    context.focus.register(id: itemID, frame: cellFrame)
                }
                let isFocused = isInteractive && context.focus.isFocused(itemID)
                let amount = store.animate(itemID, "gridFocus", to: isFocused ? 1 : 0,
                                           curve: focusCurve)
                cell(MUIGridCell(index: index, id: itemID, frame: cellFrame,
                                 isFocused: isFocused, focus: amount),
                     &list, context)
            }
        }
        if clips { list.popClip() }
    }
}
