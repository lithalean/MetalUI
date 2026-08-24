//
//  MUICategoryBar.swift
//  MetalUI
//
//  Category display (tabs) with animated selection. Two layouts matching
//  the two legacy renderer families:
//
//  - .distributed: labels in evenly-split cells across the bar (menu-style).
//  - .selectedCentered(spacing:): the SELECTED label is centered on the
//    bar's midX at the selected font size; neighbors trail either side at
//    fixed spacing in the unselected font (Creation/Build-style, per
//    CreationCategoryDisplayRenderer).
//
//  Selection vs focus: `selectedIndex` is the host's state (which category
//  content is showing); focus is the navigation cursor. The host updates
//  selection in MUIFocusEngine.onActivate (confirm / tap) or on
//  categoryNext/Previous events.
//

public struct MUICategoryItem: Hashable, Sendable {
    public let id: MUIID
    public let label: String

    public init(id: MUIID, label: String) {
        self.id = id
        self.label = label
    }

    public init(_ label: String) {
        self.id = MUIID(label)
        self.label = label
    }
}

nonisolated public enum MUICategoryBarLayout: Sendable {
    /// Evenly-split cells across the bar.
    case distributed
    /// Selected label centered on the bar's midX, neighbors at fixed spacing.
    case selectedCentered(spacing: Float)
}

public struct MUICategoryBar: MUIWidget {

    public let id: MUIID
    /// The bar rect (typically metrics.upperBarRect).
    public var frame: MUIRect
    public var items: [MUICategoryItem]
    public var selectedIndex: Int
    public var layout: MUICategoryBarLayout
    /// nil = theme body font.
    public var font: MUIFont?
    /// Distinct fonts for the selected/unselected labels (Creation: 48pt
    /// bold vs 32pt regular). nil = `font`.
    public var selectedFont: MUIFont?
    public var unselectedFont: MUIFont?
    /// nil = theme selectionColor / dimTextColor.
    public var selectedColor: MUIColor?
    public var unselectedColor: MUIColor?
    /// Element scale (metrics.scale in gamepad mode).
    public var scale: Float
    /// The animated underline (legacy sub-category indicator style).
    public var showsIndicator: Bool
    /// Underline width in base units (menu 80, creation 70), scaled by `scale`.
    public var indicatorWidth: Float
    /// Underline offset below the bar's centerline, in base units.
    public var indicatorYOffset: Float

    public init(id: MUIID, frame: MUIRect, items: [MUICategoryItem],
                selectedIndex: Int, layout: MUICategoryBarLayout = .distributed,
                font: MUIFont? = nil, selectedFont: MUIFont? = nil,
                unselectedFont: MUIFont? = nil,
                selectedColor: MUIColor? = nil, unselectedColor: MUIColor? = nil,
                scale: Float = 1, showsIndicator: Bool = true,
                indicatorWidth: Float = 80, indicatorYOffset: Float = 28) {
        self.id = id
        self.frame = frame
        self.items = items
        self.selectedIndex = selectedIndex
        self.layout = layout
        self.font = font
        self.selectedFont = selectedFont
        self.unselectedFont = unselectedFont
        self.selectedColor = selectedColor
        self.unselectedColor = unselectedColor
        self.scale = scale
        self.showsIndicator = showsIndicator
        self.indicatorWidth = indicatorWidth
        self.indicatorYOffset = indicatorYOffset
    }

    public func emit(into list: inout MUIDrawList, context: MUIContext) {
        guard !items.isEmpty else { return }
        let theme = context.theme
        let selected = max(0, min(selectedIndex, items.count - 1))
        let baseFont = font ?? theme.bodyFont
        let selFont = selectedFont ?? baseFont
        let unselFont = unselectedFont ?? baseFont
        let selColor = selectedColor ?? theme.selectionColor
        let unselColor = unselectedColor ?? theme.dimTextColor

        var indicatorX = frame.midX

        switch layout {
        case .distributed:
            let cells = MUILayout.split(frame, into: items.count, axis: .horizontal)
            for (index, item) in items.enumerated() {
                let cell = cells[index]
                context.focus.register(id: item.id, frame: cell)

                let color: MUIColor
                if index == selected {
                    color = selColor
                } else if context.focus.isFocused(item.id) {
                    color = theme.textColor
                } else {
                    color = unselColor
                }
                list.addText(MUITextCmd(
                    text: item.label,
                    font: index == selected ? selFont : unselFont,
                    position: cell.center,
                    color: color,
                    hAlign: .center,
                    vAlign: .center))
            }
            indicatorX = cells[selected].midX

        case .selectedCentered(let spacing):
            // Port of the legacy positioning: the selected label's center
            // sits on frame.midX; earlier/later labels trail at `spacing`.
            let widths = items.enumerated().map { index, item in
                context.measureText(item.label,
                                    index == selected ? selFont : unselFont)
            }
            var currentX = frame.midX - widths[selected] * 0.5
            for i in stride(from: selected - 1, through: 0, by: -1) {
                currentX -= spacing + widths[i]
            }

            for (index, item) in items.enumerated() {
                let width = widths[index]
                let itemRect = MUIRect(x: currentX - 10, y: frame.minY,
                                       width: width + 20, height: frame.height)
                context.focus.register(id: item.id, frame: itemRect)

                list.addText(MUITextCmd(
                    text: item.label,
                    font: index == selected ? selFont : unselFont,
                    position: MUIPoint(x: currentX, y: frame.midY),
                    color: index == selected ? selColor : unselColor,
                    hAlign: .leading,
                    vAlign: .lineCenter))
                currentX += width + spacing
            }
            indicatorX = frame.midX   // selected is centered by construction
        }

        if showsIndicator {
            MUISelectionIndicator.underline(
                id: MUIID("\(id.raw).indicator"),
                below: MUIPoint(x: indicatorX,
                                y: frame.midY + indicatorYOffset * scale),
                width: indicatorWidth,
                scale: scale
            ).emit(into: &list, context: context)
        }
    }
}
