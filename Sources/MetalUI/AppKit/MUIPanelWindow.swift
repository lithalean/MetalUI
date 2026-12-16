//
//  MUIPanelWindow.swift
//  MetalUI
//
//  A dropdown panel for menu bar apps: a borderless, non-activating NSPanel
//  whose whole content is one MUIHostView, over a system material (or a
//  flat color) with rounded corners and the standard window shadow.
//
//  Behaves like a menu bar popover:
//    • `show(below:)` hangs it under an MUIStatusItem (centered, kept on
//      screen) and highlights the item; `toggle(below:)` for click handlers;
//    • it closes on a click outside, when it loses key status, or on Esc
//      (Esc goes to a text field instead while one is editing);
//    • it can take the keyboard without activating the app, so arrows,
//      Return, Esc and text fields work while the frontmost app stays put.
//
//  The scene is laid out in points with the panel's content size as its
//  viewport. Set `contentSize` to resize; while shown under an item the
//  panel stays anchored there.
//

#if os(macOS)
import AppKit
import Metal
import MetalKit

public final class MUIPanelWindow: NSPanel {

    /// What draws behind the scene.
    public enum Background {
        /// A system material (vibrancy behind the window), e.g. `.popover`,
        /// `.menu`, `.hudWindow`.
        case material(NSVisualEffectView.Material)
        /// A flat color (draw your own backdrop if it should be opaque).
        case color(MUIColor)
    }

    /// The MetalUI view filling the panel.
    public let hostView: MUIHostView

    /// The interface, rebuilt on demand (see MUIHostView).
    public var scene: ((MUIContext) -> MUIScene)? {
        get { hostView.scene }
        set { hostView.scene = newValue }
    }

    /// Content size in points. While shown under an item, the panel is
    /// re-anchored after a resize (its top edge stays under the bar).
    public var panelSize: NSSize {
        didSet {
            guard panelSize != oldValue else { return }
            setContentSize(panelSize)
            if isVisible, let anchor { position(below: anchor) }
        }
    }

    public var closesOnOutsideClick = true
    public var closesOnEscape = true
    /// Points between the menu bar and the panel's top edge.
    public var gapBelowMenuBar: CGFloat = 4
    /// Called after the panel closes (any reason).
    public var onClose: (() -> Void)?

    /// The item the panel is currently shown under.
    public private(set) weak var anchor: MUIStatusItem?

    private let container: NSView
    private let cornerRadius: CGFloat
    private var outsideClickMonitor: Any?
    /// When the panel last closed because it lost key status: a click on
    /// its own status item resigns key first, and must not reopen it.
    private var lastResignClose: Date?

    /// Fails without a Metal device. `size` is the content size in points.
    public init?(size: NSSize,
                 background: Background = .material(.popover),
                 cornerRadius: CGFloat = 10,
                 device: MTLDevice? = MTLCreateSystemDefaultDevice()) {
        guard let hostView = MUIHostView(device: device) else { return nil }
        self.hostView = hostView
        self.panelSize = size
        self.cornerRadius = cornerRadius

        switch background {
        case .material(let material):
            let effect = NSVisualEffectView()
            effect.material = material
            effect.blendingMode = .behindWindow
            effect.state = .active
            effect.maskImage = Self.roundedMask(radius: cornerRadius)
            container = effect
        case .color(let color):
            container = NSView()
            container.wantsLayer = true
            container.layer?.backgroundColor = CGColor(red: CGFloat(color.r), green: CGFloat(color.g),
                                                       blue: CGFloat(color.b), alpha: CGFloat(color.a))
            container.layer?.cornerRadius = cornerRadius
            container.layer?.cornerCurve = .continuous
            container.layer?.masksToBounds = true
        }

        super.init(contentRect: NSRect(origin: .zero, size: size),
                   styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: true)

        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .statusBar
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        becomesKeyOnlyIfNeeded = false
        isMovable = false
        animationBehavior = .utilityWindow
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .transient, .ignoresCycle]

        // Transparent Metal layer over the material.
        hostView.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        hostView.wantsLayer = true
        hostView.layer?.isOpaque = false
        // Size the container first: the host view takes its bounds.
        container.frame = NSRect(origin: .zero, size: size)
        container.autoresizingMask = [.width, .height]
        hostView.frame = container.bounds
        hostView.autoresizingMask = [.width, .height]
        container.addSubview(hostView)
        contentView = container
    }

    // Borderless windows refuse key status by default; the panel needs it
    // for keyboard input.
    public override var canBecomeKey: Bool { true }
    public override var canBecomeMain: Bool { false }

    // MARK: - Showing

    /// Shows the panel under `item`, takes the keyboard, and highlights the item.
    public func show(below item: MUIStatusItem) {
        anchor?.setHighlighted(false)
        anchor = item
        position(below: item)
        item.setHighlighted(true)
        alphaValue = 0
        makeKeyAndOrderFront(nil)
        hostView.window?.makeFirstResponder(hostView)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.12
            animator().alphaValue = 1
        }
        installOutsideClickMonitor()
    }

    /// Opens under `item`, or closes if already open there. Use from the
    /// item's `onClick`.
    public func toggle(below item: MUIStatusItem) {
        if isVisible && anchor === item {
            dismiss()
            return
        }
        // The click that triggered this already closed us via resignKey.
        if anchor === item, let lastResignClose, Date().timeIntervalSince(lastResignClose) < 0.3 {
            self.lastResignClose = nil
            return
        }
        show(below: item)
    }

    /// Closes the panel and un-highlights its item.
    public func dismiss() {
        guard isVisible else { return }
        removeOutsideClickMonitor()
        anchor?.setHighlighted(false)
        hostView.focus.pointerExited()
        orderOut(nil)
        onClose?()
    }

    public override func close() {
        dismiss()
        super.close()
    }

    public override func resignKey() {
        super.resignKey()
        guard isVisible, closesOnOutsideClick else { return }
        lastResignClose = Date()
        dismiss()
    }

    public override func sendEvent(_ event: NSEvent) {
        if closesOnEscape, event.type == .keyDown, event.keyCode == 53,
           !hostView.focus.wantsTextInput {
            dismiss()
            return
        }
        super.sendEvent(event)
    }

    // MARK: - Placement

    /// Centers the panel under the item's button, kept inside the screen's
    /// visible area.
    private func position(below item: MUIStatusItem) {
        guard let buttonFrame = item.screenFrame else { return }
        let screen = NSScreen.screens.first { $0.frame.intersects(buttonFrame) } ?? NSScreen.main
        let size = frame.size
        var origin = NSPoint(x: buttonFrame.midX - size.width / 2,
                             y: buttonFrame.minY - gapBelowMenuBar - size.height)
        if let visible = screen?.visibleFrame {
            let margin: CGFloat = 6
            origin.x = min(max(origin.x, visible.minX + margin), visible.maxX - margin - size.width)
            origin.y = max(origin.y, visible.minY + margin)
        }
        setFrameOrigin(origin)
    }

    // MARK: - Outside clicks

    private func installOutsideClickMonitor() {
        guard closesOnOutsideClick, outsideClickMonitor == nil else { return }
        // Global monitors see clicks in other apps (our own windows deliver
        // through resignKey instead).
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.dismiss() }
        }
    }

    private func removeOutsideClickMonitor() {
        if let outsideClickMonitor { NSEvent.removeMonitor(outsideClickMonitor) }
        outsideClickMonitor = nil
    }

    /// A stretchable rounded-rect mask for NSVisualEffectView.
    private static func roundedMask(radius: CGFloat) -> NSImage {
        let edge = radius * 2 + 1
        let image = NSImage(size: NSSize(width: edge, height: edge), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }
}
#endif
