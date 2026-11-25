//
//  MUIView.swift
//  MetalUI
//
//  The SwiftUI bridge: one MTKView wrapping the ONE MUIRenderer. A feature
//  replaces its stack of layered per-widget Metal views with a single
//  MUIView (design doc §15).
//
//  Display driving (design doc §18.4): MTKView's built-in loop, continuous
//  while the view exists — a menu is only in the hierarchy while open, so
//  hosts pause by removing the view. Set `isPaused`/`enableSetNeedsDisplay`
//  on the MTKView later if a host needs finer control.
//

import MetalKit
import SwiftUI

public struct MUIView {

    public var theme: MUITheme
    /// Host-owned focus engine (the host feeds it MUIInputEvents and
    /// receives onActivate/onCancel). nil = renderer-owned engine, pointer
    /// input only.
    public var focus: MUIFocusEngine?
    /// Host-owned artwork for MUIImage widgets. nil = renderer-owned
    /// (empty) library.
    public var images: MUIImageLibrary?
    /// Rebuilt each frame from host state. Receives the frame context
    /// (viewport in layout units, theme, focus, retained store) so hosts
    /// can resolve MUIMenuMetrics for the current size.
    public var scene: (MUIContext) -> MUIScene

    public init(theme: MUITheme = .game, focus: MUIFocusEngine? = nil,
                images: MUIImageLibrary? = nil,
                scene: @escaping (MUIContext) -> MUIScene) {
        self.theme = theme
        self.focus = focus
        self.images = images
        self.scene = scene
    }

    public final class Coordinator {
        let renderer: MUIRenderer?

        init() {
            if let device = MTLCreateSystemDefaultDevice() {
                renderer = MUIRenderer(device: device)
            } else {
                renderer = nil
            }
        }
    }

    private func makeMTKView(coordinator: Coordinator) -> MTKView {
        let view = MTKView(frame: .zero, device: MTLCreateSystemDefaultDevice())
        view.delegate = coordinator.renderer
        view.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        view.colorPixelFormat = .bgra8Unorm
        // false so snapshots/previews can read the drawable back; flip to
        // true if profiling ever shows it matters for a menu-sized surface.
        view.framebufferOnly = false
        view.isPaused = false
        view.enableSetNeedsDisplay = false
        #if os(iOS) || os(tvOS)
        view.isOpaque = false
        view.backgroundColor = .clear
        #else
        view.layer?.isOpaque = false
        #endif
        return view
    }

    private func apply(to coordinator: Coordinator, view: MTKView) {
        coordinator.renderer?.theme = theme
        coordinator.renderer?.sceneProvider = scene
        if let focus {
            coordinator.renderer?.focus = focus
        }
        if let images {
            coordinator.renderer?.images = images
        }
        // Kick one synchronous frame: snapshot environments (previews,
        // XCUI screenshots) capture before the display link's first tick.
        view.draw()
    }
}

#if os(macOS)
extension MUIView: NSViewRepresentable {
    public func makeCoordinator() -> Coordinator { Coordinator() }

    public func makeNSView(context: Context) -> MTKView {
        let view = makeMTKView(coordinator: context.coordinator)
        apply(to: context.coordinator, view: view)
        return view
    }

    public func updateNSView(_ nsView: MTKView, context: Context) {
        apply(to: context.coordinator, view: nsView)
    }
}
#else
extension MUIView: UIViewRepresentable {
    public func makeCoordinator() -> Coordinator { Coordinator() }

    public func makeUIView(context: Context) -> MTKView {
        let view = makeMTKView(coordinator: context.coordinator)
        apply(to: context.coordinator, view: view)
        return view
    }

    public func updateUIView(_ uiView: MTKView, context: Context) {
        apply(to: context.coordinator, view: uiView)
    }
}
#endif

// MARK: - Phase 0 demo

/// The Phase 0 gate demo scene: menu chrome from MUIMenuMetrics — upper/
/// lower bars, main panel, two themed sub-windows, and text runs.
private func demoScene(_ context: MUIContext) -> MUIScene {
    let metrics = MUIMenuMetrics.compute(
        viewportSize: context.viewportSize.simd,
        mode: .touch)
    let subWindows = MUILayout.hstack(
        [MUISize(metrics.subWindowSize), MUISize(metrics.subWindowSize)],
        in: MUIRect(center: MUIPoint(x: metrics.barCenterX,
                                     y: metrics.mainPanelRect.midY + metrics.subWindowVerticalOffset),
                    size: MUISize(width: metrics.subWindowSize.x * 2 + metrics.subWindowGap,
                                  height: metrics.subWindowSize.y)),
        spacing: metrics.subWindowGap)

    return MUIScene {
        MUIPanel(id: "upperBar", frame: metrics.upperBarRect)
        MUIPanel(id: "mainPanel", frame: metrics.mainPanelRect)
        MUIPanel(id: "lowerBar", frame: metrics.lowerBarRect)
        MUIPanel(id: "subLeft", frame: subWindows[0], style: .subWindow,
                 cornerRadius: metrics.subWindowCornerRadius,
                 borderWidth: metrics.subWindowBorderWidth)
        MUIPanel(id: "subRight", frame: subWindows[1], style: .subWindow,
                 cornerRadius: metrics.subWindowCornerRadius,
                 borderWidth: metrics.subWindowBorderWidth)
        MUICategoryBar(
            id: "categories",
            frame: metrics.upperBarRect.insetBy(dx: 60, dy: 0),
            items: [MUICategoryItem("Inventory"), MUICategoryItem("Quests"),
                    MUICategoryItem("Settings"), MUICategoryItem("System")],
            selectedIndex: 1,
            scale: metrics.scale)
        MUIActionHint(
            id: "hints",
            prompts: [MUIActionPrompt(button: "A", label: "Select"),
                      MUIActionPrompt(button: "B", label: "Back"),
                      MUIActionPrompt(button: "Y", label: "Close")],
            centeredIn: metrics.lowerBarRect)
    }
}

/// Live canvas: the real MUIView/MTKView path (snapshot tools can't capture
/// presented Metal drawables — run interactively to see this one).
#Preview("MetalUI Phase 0 (live)") {
    MUIView { demoScene($0) }
        .ignoresSafeArea()
        .background(Color(red: 0.35, green: 0.42, blue: 0.35))
}

/// Snapshot-friendly: the same scene through the offscreen render path
/// (also the visual-diff harness for the Phase 2 parity gate).
#Preview("MetalUI Phase 0 (offscreen snapshot)") {
    OffscreenDemo()
        .ignoresSafeArea()
        .background(Color(red: 0.35, green: 0.42, blue: 0.35))
}

private struct OffscreenDemo: View {
    var body: some View {
        if let image = Self.render() {
            Image(decorative: image, scale: 2)
        } else {
            Text("No Metal device / shader library")
        }
    }

    static func render() -> CGImage? {
        guard let device = MTLCreateSystemDefaultDevice(),
              let renderer = MUIRenderer(device: device) else { return nil }
        renderer.sceneProvider = { demoScene($0) }
        return renderer.renderImage(size: MUISize(width: 2400, height: 1600))
    }
}

// MARK: - Phase 1 demo (focus + category bar + action hints)

/// The Phase 1 gate: a category bar navigable by injected MUIInputEvents
/// with animated selection. Run interactively; the buttons below the menu
/// (and ←/→/tap on the bar) inject events exactly the way the game's
/// ControllerModel adapter will.
#Preview("MetalUI Phase 1 (interactive)") {
    Phase1Demo()
}

private struct Phase1Demo: View {
    @State private var focus = MUIFocusEngine()
    @State private var selected = 0
    private static let categories = ["Inventory", "Quests", "Settings", "System"]

    var body: some View {
        ZStack(alignment: .bottom) {
            MUIView(focus: focus) { context in
                let metrics = MUIMenuMetrics.compute(
                    viewportSize: context.viewportSize.simd, mode: .touch)
                return MUIScene {
                    MUIPanel(id: "upperBar", frame: metrics.upperBarRect)
                    MUIPanel(id: "mainPanel", frame: metrics.mainPanelRect)
                    MUIPanel(id: "lowerBar", frame: metrics.lowerBarRect)
                    MUICategoryBar(
                        id: "categories",
                        frame: metrics.upperBarRect.insetBy(dx: 60, dy: 0),
                        items: Self.categories.enumerated().map {
                            MUICategoryItem(id: MUIID("cat-\($0.offset)"), label: $0.element)
                        },
                        selectedIndex: selected,
                        scale: metrics.scale)
                    MUIText(id: "content", Self.categories[selected],
                            font: .system(pointSize: 40),
                            centeredIn: metrics.mainPanelRect)
                    MUIActionHint(
                        id: "hints",
                        prompts: [MUIActionPrompt(button: "A", label: "Select"),
                                  MUIActionPrompt(button: "B", label: "Back")],
                        centeredIn: metrics.lowerBarRect)
                }
            }
            .ignoresSafeArea()

            HStack(spacing: 12) {
                Button("←") { focus.send(.move(.left)) }
                Button("→") { focus.send(.move(.right)) }
                Button("A (confirm)") { focus.send(.confirm) }
            }
            .padding(.bottom, 24)
        }
        .background(Color(red: 0.35, green: 0.42, blue: 0.35))
        .onAppear {
            focus.onActivate = { id in
                if let index = Self.categories.indices.first(where: { "cat-\($0)" == id.raw }) {
                    selected = index
                }
            }
        }
    }
}
