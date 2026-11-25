//
//  MUIContainers.swift
//  MetalUI
//
//  Widgets that hold other widgets: plain groups, clipping, z-layers, and
//  the vertical scroll view. Content is injected as widgets (design doc §8:
//  MetalUI owns the frame, clipping, and scroll; the host owns what's in it).
//

/// Emits its children in order. Lets hosts build a subtree in a function
/// and drop it into a scene as one widget.
public struct MUIGroup: MUIWidget {
    public let id: MUIID
    public var children: [any MUIWidget]

    public init(id: MUIID, children: [any MUIWidget]) {
        self.id = id
        self.children = children
    }

    public init(id: MUIID, @MUISceneBuilder _ content: () -> [any MUIWidget]) {
        self.init(id: id, children: content())
    }

    public func emit(into list: inout MUIDrawList, context: MUIContext) {
        for child in children {
            child.emit(into: &list, context: context)
        }
    }
}

/// Children are drawn — and hit-tested — only inside `rect`.
public struct MUIClip: MUIWidget {
    public let id: MUIID
    public var rect: MUIRect
    public var children: [any MUIWidget]

    public init(id: MUIID, rect: MUIRect, children: [any MUIWidget]) {
        self.id = id
        self.rect = rect
        self.children = children
    }

    public init(id: MUIID, rect: MUIRect, @MUISceneBuilder _ content: () -> [any MUIWidget]) {
        self.init(id: id, rect: rect, children: content())
    }

    public func emit(into list: inout MUIDrawList, context: MUIContext) {
        list.pushClip(rect)
        context.focus.pushClip(rect)
        for child in children {
            child.emit(into: &list, context: context)
        }
        context.focus.popClip()
        list.popClip()
    }
}

/// Draws its children above everything emitted before it (popovers,
/// overlays, drag highlights). Everything emitted after it draws above
/// the children.
public struct MUILayer: MUIWidget {
    public let id: MUIID
    public var children: [any MUIWidget]

    public init(id: MUIID, children: [any MUIWidget]) {
        self.id = id
        self.children = children
    }

    public init(id: MUIID, @MUISceneBuilder _ content: () -> [any MUIWidget]) {
        self.init(id: id, children: content())
    }

    public func emit(into list: inout MUIDrawList, context: MUIContext) {
        list.beginLayer()
        for child in children {
            child.emit(into: &list, context: context)
        }
        list.beginLayer()
    }
}

/// A vertically scrolling, clipped region. The host lays its content out
/// from `origin` (the content's top-left, already offset by the scroll
/// position) and returns the widgets plus the total content height. The
/// offset is retained by MUIScrollEngine and driven by injected scroll
/// input; an overlay scroll indicator shows when content overflows.
public struct MUIScrollView: MUIWidget {
    public let id: MUIID
    public var frame: MUIRect
    /// nil = theme dim text color at low opacity.
    public var indicatorColor: MUIColor?
    private let content: (_ origin: MUIPoint) -> (widgets: [any MUIWidget], height: Float)

    public init(id: MUIID, frame: MUIRect, indicatorColor: MUIColor? = nil,
                content: @escaping (_ origin: MUIPoint) -> (widgets: [any MUIWidget], height: Float)) {
        self.id = id
        self.frame = frame
        self.indicatorColor = indicatorColor
        self.content = content
    }

    public func emit(into list: inout MUIDrawList, context: MUIContext) {
        let offset = context.scroll.offset(for: id, viewport: frame)
        let (widgets, height) = content(MUIPoint(x: frame.minX, y: frame.minY - offset))

        list.pushClip(frame)
        context.focus.pushClip(frame)
        for widget in widgets {
            widget.emit(into: &list, context: context)
        }
        context.focus.popClip()
        list.popClip()

        if context.scroll.setContentHeight(height, for: id, viewportHeight: frame.height) {
            context.requestRedraw()
        }

        // Overlay indicator (drawn after the pop, so above the content).
        guard height > frame.height + 0.5 else { return }
        let inset: Float = 3
        let width: Float = 5
        let track = frame.height - inset * 2
        let barHeight = max(28, track * frame.height / height)
        let progress = min(max(offset / (height - frame.height), 0), 1)
        let bar = MUIRect(x: frame.maxX - inset - width,
                          y: frame.minY + inset + (track - barHeight) * progress,
                          width: width, height: barHeight)
        list.addPanel(MUIPanelCmd(rect: bar, cornerRadius: width * 0.5,
                                  color: indicatorColor ?? context.theme.dimTextColor.opacity(0.35)))
    }
}
