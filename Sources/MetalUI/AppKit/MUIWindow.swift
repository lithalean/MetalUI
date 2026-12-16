//
//  MUIWindow.swift
//  MetalUI
//
//  A regular titled window whose whole content is one MUIHostView, over a
//  system material: settings, about and inspector windows for AppKit apps
//  (including menu bar apps, which have no windows of their own).
//
//    • `show()` brings it forward and activates the app, which an accessory
//      (menu bar) app must do for a window to take the keyboard; the first
//      show centers it.
//    • Esc and ⌘W close it. Accessory apps have no main menu, so ⌘W would
//      otherwise do nothing.
//    • `onClose` runs after any close (button, key, `close()`).
//
//  The scene is laid out in points with the content size as its viewport.
//

#if os(macOS)
import AppKit
import Metal
import MetalKit

public final class MUIWindow: NSWindow {

    /// The MetalUI view filling the content area.
    public let hostView: MUIHostView

    /// The interface, rebuilt on demand (see MUIHostView).
    public var scene: ((MUIContext) -> MUIScene)? {
        get { hostView.scene }
        set { hostView.scene = newValue }
    }

    public var closesOnEscape = true
    /// Called after the window closes (any reason).
    public var onClose: (() -> Void)?

    private var hasBeenShown = false

    /// Fails without a Metal device. `size` is the content size in points.
    public init?(title: String, size: NSSize,
                 material: NSVisualEffectView.Material = .windowBackground,
                 device: MTLDevice? = MTLCreateSystemDefaultDevice()) {
        guard let hostView = MUIHostView(device: device) else { return nil }
        self.hostView = hostView
        super.init(contentRect: NSRect(origin: .zero, size: size),
                   styleMask: [.titled, .closable, .miniaturizable],
                   backing: .buffered, defer: true)
        self.title = title
        isReleasedWhenClosed = false
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]

        let effect = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
        effect.material = material
        effect.blendingMode = .behindWindow
        effect.state = .followsWindowActiveState
        effect.autoresizingMask = [.width, .height]

        // Transparent Metal layer over the material. Size the container
        // first: the host view takes its bounds.
        hostView.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        hostView.wantsLayer = true
        hostView.layer?.isOpaque = false
        hostView.frame = effect.bounds
        hostView.autoresizingMask = [.width, .height]
        effect.addSubview(hostView)
        contentView = effect
    }

    /// Shows the window in front, with the keyboard; centered the first time.
    public func show() {
        if !hasBeenShown {
            hasBeenShown = true
            center()
        }
        NSApp.activate()
        makeKeyAndOrderFront(nil)
        makeFirstResponder(hostView)
    }

    public override func close() {
        let wasVisible = isVisible
        hostView.focus.pointerExited()
        super.close()
        if wasVisible { onClose?() }
    }

    public override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, !hostView.focus.wantsTextInput {
            let commandW = event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command
                && event.charactersIgnoringModifiers == "w"
            if commandW || (closesOnEscape && event.keyCode == 53) {
                close()
                return
            }
        }
        super.sendEvent(event)
    }
}
#endif
