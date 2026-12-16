//
//  MUIStatusItem.swift
//  MetalUI
//
//  A menu bar item drawn by MetalUI. The status bar can only show an image,
//  so the item owns a small MUIRenderer and renders its scene offscreen
//  (`MUIRenderer.renderImage`) into the button's image, at the menu bar's
//  backing scale, laid out in points.
//
//  Drawing is on demand, like MUIHostView: the image is re-rendered when
//    • @Observable state the scene read last time changes (the scene is
//      built inside withObservationTracking),
//    • the menu bar appearance flips (light/dark wallpaper, Reduce
//      Transparency), or the backing scale changes,
//    • the renderer asks (an animation is still moving), or
//    • the host calls `setNeedsDisplay()`.
//  Several changes in one run-loop turn coalesce into one render.
//
//  Clicks are reported through `onClick` / `onRightClick`; pair the item
//  with an MUIPanelWindow for a dropdown (`MUIPanelWindow.toggle(below:)`).
//

#if os(macOS)
import AppKit
import Metal
import Observation

/// The menu bar's current look, for scenes that pick their own colors
/// (non-template items).
nonisolated public enum MUIMenuBarAppearance: Hashable, Sendable {
    case light
    case dark

    /// Primary text/glyph color the system uses on this menu bar.
    public var foreground: MUIColor {
        switch self {
        case .light: MUIColor(r: 0, g: 0, b: 0, a: 0.85)
        case .dark: MUIColor(r: 1, g: 1, b: 1, a: 0.9)
        }
    }

    /// Secondary (dimmed) text color on this menu bar.
    public var secondary: MUIColor {
        switch self {
        case .light: MUIColor(r: 0, g: 0, b: 0, a: 0.5)
        case .dark: MUIColor(r: 1, g: 1, b: 1, a: 0.55)
        }
    }

    /// A quiet fill behind values, such as the empty part of a meter or bar.
    /// The alphas differ because a dark tint at low alpha reads far weaker
    /// on a light bar than a light tint does on a dark one. Measured over
    /// typical bars, both land about 45 levels from the bar's own color.
    public var track: MUIColor {
        switch self {
        case .light: MUIColor(r: 0, g: 0, b: 0, a: 0.45)
        case .dark: MUIColor(r: 1, g: 1, b: 1, a: 0.18)
        }
    }
}

public final class MUIStatusItem {

    /// The underlying AppKit item (for autosave names, menus, visibility).
    public let item: NSStatusItem
    public let renderer: MUIRenderer

    /// The item's content, laid out in points: the viewport is
    /// `width × menuBarHeight`, origin top-left.
    public var scene: ((MUIContext) -> MUIScene)? {
        didSet { setNeedsDisplay() }
    }

    /// Item width in points. Changing it resizes the item in the bar.
    public var width: Float {
        didSet {
            guard width != oldValue else { return }
            item.length = CGFloat(width)
            setNeedsDisplay()
        }
    }

    /// When true, the image is a template: the system tints it to match the
    /// menu bar (draw in any opaque color; only alpha is kept) and shows the
    /// standard pressed state. Colored content (graphs, status dots) needs
    /// false and picks colors from `appearance`.
    public var isTemplate: Bool = false {
        didSet { setNeedsDisplay() }
    }

    /// Light or dark menu bar, for non-template scenes. Changes re-render.
    public private(set) var appearance: MUIMenuBarAppearance = .dark

    /// Menu bar thickness in points (the scene's viewport height).
    public var menuBarHeight: Float { Float(NSStatusBar.system.thickness) }

    /// Left click (or a click without a right-click handler).
    public var onClick: ((MUIStatusItem) -> Void)?
    /// Right click or control-click. nil = treated as a left click.
    public var onRightClick: ((MUIStatusItem) -> Void)?

    /// Accessibility label for the button (VoiceOver can't read the image).
    public var accessibilityLabel: String? {
        get { item.button?.accessibilityLabel() }
        set { item.button?.setAccessibilityLabel(newValue) }
    }

    private var renderScheduled = false
    /// Renders so far (tests check an idle item stays idle).
    private(set) var renderCount = 0
    /// Renders that produced a new image (unchanged scenes don't).
    private(set) var imageCount = 0
    private var appearanceObservation: NSKeyValueObservation?
    private var screenObserver: NSObjectProtocol?
    private let clickTarget = ClickTarget()

    /// Fails without a Metal device. `width` is in points.
    public init?(width: Float, device: MTLDevice? = MTLCreateSystemDefaultDevice()) {
        guard let device, let renderer = MUIRenderer(device: device) else { return nil }
        self.renderer = renderer
        self.width = width
        self.item = NSStatusBar.system.statusItem(withLength: CGFloat(width))

        renderer.onNeedsRedraw = { [weak self] in self?.setNeedsDisplay() }

        if let button = item.button {
            button.imagePosition = .imageOnly
            button.imageScaling = .scaleNone
            clickTarget.owner = self
            button.target = clickTarget
            button.action = #selector(ClickTarget.clicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            // AppKit posts this KVO change spuriously (e.g. whenever the
            // button's image is set), so only a real light/dark flip may
            // re-render; otherwise every render would schedule the next one.
            appearanceObservation = button.observe(\.effectiveAppearance) { [weak self] button, _ in
                DispatchQueue.main.async {
                    guard let self, Self.appearance(of: button) != self.appearance else { return }
                    self.setNeedsDisplay()
                }
            }
        }
        // The bar can move to a screen with another backing scale.
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.setNeedsDisplay() }
        }
        setNeedsDisplay()
    }

    isolated deinit {
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
        NSStatusBar.system.removeStatusItem(item)
    }

    /// The button's frame on screen (for anchoring panels), or nil while
    /// the item isn't in the bar.
    public var screenFrame: NSRect? {
        guard let button = item.button, let window = button.window else { return nil }
        return window.convertToScreen(button.convert(button.bounds, to: nil))
    }

    /// Shows the button as pressed (e.g. while its panel is open).
    public func setHighlighted(_ highlighted: Bool) {
        item.button?.highlight(highlighted)
    }

    /// Re-renders on the next run-loop turn (coalesced).
    public func setNeedsDisplay() {
        guard !renderScheduled else { return }
        renderScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.renderScheduled = false
            self.render()
        }
    }

    /// Renders now. Normally called for you; exposed for tests and for
    /// hosts that need the image updated synchronously.
    public func render() {
        guard let button = item.button else { return }
        renderCount += 1
        appearance = Self.appearance(of: button)

        let scale = Float(button.window?.backingScaleFactor
                          ?? NSScreen.main?.backingScaleFactor ?? 2)
        let size = MUISize(width: width, height: menuBarHeight)
        renderer.contentScale = scale
        renderer.sceneProvider = { [weak self] context in
            guard let self, let scene = self.scene else { return MUIScene() }
            return withObservationTracking {
                scene(context)
            } onChange: { [weak self] in
                DispatchQueue.main.async { self?.setNeedsDisplay() }
            }
        }
        // Most ticks redraw the same pixels (a slow-moving percentage):
        // skip the GPU pass and the image swap, which also spares AppKit a
        // status-bar relayout.
        let cgImage: CGImage
        switch renderer.renderImageIfChanged(
            size: MUISize(width: size.width * scale, height: size.height * scale)) {
        case .image(let image):
            cgImage = image
            imageCount += 1
        case .unchanged:
            button.image?.isTemplate = isTemplate
            return
        case .failed:
            button.image = nil
            return
        }
        let image = NSImage(cgImage: cgImage,
                            size: NSSize(width: CGFloat(size.width), height: CGFloat(size.height)))
        image.isTemplate = isTemplate
        button.image = image
    }

    // MARK: - Private

    private static func appearance(of view: NSView) -> MUIMenuBarAppearance {
        let match = view.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua,
                                                              .vibrantDark, .vibrantLight])
        return match == .darkAqua || match == .vibrantDark ? .dark : .light
    }

    fileprivate func handleClick() {
        let event = NSApp.currentEvent
        let isRight = event?.type == .rightMouseUp
            || (event?.modifierFlags.contains(.control) ?? false)
        if isRight, let onRightClick {
            onRightClick(self)
        } else {
            onClick?(self)
        }
    }

    /// NSObject trampoline for the button's target/action.
    private final class ClickTarget: NSObject {
        weak var owner: MUIStatusItem?
        @objc func clicked(_ sender: Any?) { owner?.handleClick() }
    }
}
#endif
