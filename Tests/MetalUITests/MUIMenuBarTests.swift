//
//  MUIMenuBarTests.swift
//  MetalUITests
//
//  The menu bar layer: MUIStatusItem renders its scene into the button
//  image (size, scale, template flag, pixels) and re-renders when observed
//  state changes; MUIPanelWindow hosts a transparent MUIHostView, resizes,
//  and closes on Esc / dismiss. Skips quietly without a Metal device.
//

#if os(macOS)
import AppKit
import Metal
import MetalKit
import Observation
import Testing
@testable import MetalUI

@Observable
private final class Level {
    var value: Float = 0.25
}

// Serialized: status items added/removed by parallel tests reshuffle the
// bar and legitimately re-render each other's items.
@Suite("Menu bar", .serialized)
@MainActor
struct MUIMenuBarTests {

    /// Alpha of the image pixel at (x, y) in pixels, top-left origin.
    private func alpha(_ image: CGImage, x: Int, y: Int) -> UInt8 {
        let width = image.width, height = image.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let context = CGContext(data: &bytes, width: width, height: height, bitsPerComponent: 8,
                                bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return bytes[(y * width + x) * 4 + 3]
    }

    private func cgImage(_ item: MUIStatusItem) -> CGImage? {
        item.item.button?.image?.cgImage(forProposedRect: nil, context: nil, hints: nil)
    }

    @Test("status item renders its scene into a point-sized, pixel-dense image")
    func statusItemImage() throws {
        guard MTLCreateSystemDefaultDevice() != nil else { return }
        let item = try #require(MUIStatusItem(width: 30))
        item.isTemplate = true
        // Left half filled, right half empty.
        item.scene = { context in
            MUIScene {
                MUIPanel(id: "fill", frame: MUIRect(x: 0, y: 0, width: 15, height: context.bounds.height),
                         style: .custom(color: .black, borderWidth: 0, borderColor: .clear), cornerRadius: 0)
            }
        }
        item.render()

        let image = try #require(item.item.button?.image)
        #expect(image.size.width == 30)
        #expect(image.size.height == CGFloat(item.menuBarHeight))
        #expect(image.isTemplate)

        let cg = try #require(cgImage(item))
        let scale = cg.width / 30
        #expect(scale >= 1)
        #expect(cg.height == Int(item.menuBarHeight) * scale)
        let midY = cg.height / 2
        #expect(alpha(cg, x: 5 * scale, y: midY) > 200)
        #expect(alpha(cg, x: 25 * scale, y: midY) == 0)
    }

    @Test("status item keeps its image when the scene draws the same thing")
    func statusItemSkipsUnchangedFrames() throws {
        guard MTLCreateSystemDefaultDevice() != nil else { return }
        let item = try #require(MUIStatusItem(width: 30))
        var width: Float = 10
        item.scene = { context in
            MUIScene {
                MUIPanel(id: "bar", frame: MUIRect(x: 0, y: 0, width: width, height: context.bounds.height),
                         style: .custom(color: .white, borderWidth: 0, borderColor: .clear), cornerRadius: 0)
            }
        }
        item.render()
        let first = item.item.button?.image
        #expect(item.imageCount == 1)
        item.render()                                   // same drawing: no new image
        #expect(item.imageCount == 1)
        #expect(item.item.button?.image === first)
        width = 20
        item.render()                                   // changed: new image
        #expect(item.imageCount == 2)
        #expect(item.item.button?.image !== first)
    }

    @Test("status item re-renders when observed state changes, and resizes with width")
    func statusItemObservation() async throws {
        guard MTLCreateSystemDefaultDevice() != nil else { return }
        let item = try #require(MUIStatusItem(width: 40))
        let level = Level()
        item.scene = { context in
            MUIScene {
                MUIPanel(id: "bar",
                         frame: MUIRect(x: 0, y: 0, width: 40 * level.value, height: context.bounds.height),
                         style: .custom(color: .white, borderWidth: 0, borderColor: .clear), cornerRadius: 0)
            }
        }
        item.render()
        let before = try #require(cgImage(item))
        let scale = before.width / 40
        #expect(alpha(before, x: 30 * scale, y: before.height / 2) == 0)

        level.value = 1
        // onChange → main-queue hop → coalesced render on the next turn.
        try await Task.sleep(for: .milliseconds(100))
        let after = try #require(cgImage(item))
        #expect(alpha(after, x: 30 * scale, y: after.height / 2) > 200)

        item.width = 52
        #expect(item.item.length == 52)
        try await Task.sleep(for: .milliseconds(100))
        #expect(item.item.button?.image?.size.width == 52)
    }

    @Test("an idle status item stops rendering (no self-triggered redraw loop)")
    func statusItemStaysIdle() async throws {
        guard MTLCreateSystemDefaultDevice() != nil else { return }
        let item = try #require(MUIStatusItem(width: 30))
        item.scene = { context in
            MUIScene {
                MUIText(id: "t", "42%", font: .system(pointSize: 12), centeredIn: context.bounds)
            }
        }
        // Let the initial render(s) settle, then nothing should render again.
        try await Task.sleep(for: .milliseconds(200))
        let settled = item.renderCount
        #expect(settled >= 1)
        try await Task.sleep(for: .milliseconds(500))
        // Without the effectiveAppearance guard this keeps climbing: each render
        // set the image, which re-fired the KVO, which scheduled a render.
        #expect(item.renderCount == settled)
    }

    @Test("menu bar appearance colors")
    func appearanceColors() {
        #expect(MUIMenuBarAppearance.dark.foreground.r == 1)
        #expect(MUIMenuBarAppearance.light.foreground.r == 0)
        #expect(MUIMenuBarAppearance.dark.secondary.a < MUIMenuBarAppearance.dark.foreground.a)
        // Tracks are tints of the foreground, quieter than secondary text.
        for appearance in [MUIMenuBarAppearance.light, .dark] {
            #expect(appearance.track.r == appearance.foreground.r)
            #expect(appearance.track.a < appearance.secondary.a)
        }
    }

    @Test("panel hosts a transparent MetalUI view filling its content")
    func panelSetup() throws {
        guard MTLCreateSystemDefaultDevice() != nil else { return }
        let panel = try #require(MUIPanelWindow(size: NSSize(width: 280, height: 150)))
        #expect(panel.canBecomeKey)
        #expect(!panel.isOpaque)
        #expect(panel.styleMask.contains(.nonactivatingPanel))
        #expect(panel.hostView.clearColor.alpha == 0)
        #expect(panel.hostView.isDescendant(of: try #require(panel.contentView)))
        #expect(panel.hostView.frame.size == NSSize(width: 280, height: 150))

        panel.panelSize = NSSize(width: 320, height: 200)
        #expect(panel.contentLayoutRect.size == NSSize(width: 320, height: 200))
        #expect(panel.hostView.frame.size == NSSize(width: 320, height: 200))

        let flat = try #require(MUIPanelWindow(size: NSSize(width: 100, height: 100),
                                               background: .color(MUIColor(r: 0.1, g: 0.1, b: 0.1))))
        #expect(!(flat.contentView is NSVisualEffectView))
    }

    @Test("panel shows under its item, closes on Esc and dismiss, and toggles")
    func panelShowAndClose() throws {
        guard MTLCreateSystemDefaultDevice() != nil else { return }
        let item = try #require(MUIStatusItem(width: 24))
        let panel = try #require(MUIPanelWindow(size: NSSize(width: 200, height: 120)))
        var closes = 0
        panel.onClose = { closes += 1 }

        panel.toggle(below: item)
        #expect(panel.isVisible)
        #expect(panel.anchor === item)
        // Hangs below the bar. (A test process's item may get no slot in the
        // bar; its button is then off screen and the panel is just clamped.)
        if let button = item.screenFrame,
           let screen = NSScreen.screens.first(where: { $0.frame.contains(button) }),
           button.minY >= screen.visibleFrame.maxY {
            #expect(panel.frame.maxY <= button.minY)
        }
        if let visible = NSScreen.main?.visibleFrame {
            #expect(visible.contains(panel.frame))
        }

        let escape = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
            windowNumber: panel.windowNumber, context: nil, characters: "\u{1b}",
            charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53))
        panel.sendEvent(escape)
        #expect(!panel.isVisible)
        #expect(closes == 1)

        panel.show(below: item)
        #expect(panel.isVisible)
        panel.toggle(below: item)
        #expect(!panel.isVisible)
        #expect(closes == 2)

        // Dismissing a hidden panel is a no-op.
        panel.dismiss()
        #expect(closes == 2)
    }
}
#endif
