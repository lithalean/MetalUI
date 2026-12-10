//
//  MUIDesktopTests.swift
//  MetalUITests
//
//  The desktop/app layer: scroll engine, hover/press/actions and clipped
//  hit-testing in the focus engine, text fitting, controls, and the
//  renderer's Retina scale, clipping, layers, images, and on-demand glyphs
//  (pixel-verified offscreen; GPU tests skip without a Metal device).
//

import CoreGraphics
import Metal
import Testing
@testable import MetalUI

@Suite("Scroll engine")
struct MUIScrollEngineTests {

    @Test func offsetsClampToContentAndRouteByPointer() {
        let scroll = MUIScrollEngine()
        let viewport = MUIRect(x: 0, y: 0, width: 100, height: 200)

        scroll.beginFrame()
        #expect(scroll.offset(for: "list", viewport: viewport) == 0)
        scroll.setContentHeight(500, for: "list", viewportHeight: 200)
        scroll.endFrame()

        #expect(scroll.scroll(by: 120, at: MUIPoint(x: 50, y: 50)))
        #expect(scroll.currentOffset("list") == 120)
        #expect(scroll.scroll(by: 1000, at: MUIPoint(x: 50, y: 50)))
        #expect(scroll.currentOffset("list") == 300)                  // 500 − 200
        #expect(!scroll.scroll(by: 10, at: MUIPoint(x: 150, y: 50)))  // outside the region

        // Content shrinks: offset is pulled back and a redraw is requested.
        scroll.beginFrame()
        _ = scroll.offset(for: "list", viewport: viewport)
        #expect(scroll.setContentHeight(250, for: "list", viewportHeight: 200))
        #expect(scroll.currentOffset("list") == 50)
        scroll.endFrame()

        // A scroll view that stops being emitted forgets its offset.
        scroll.beginFrame()
        scroll.endFrame()
        #expect(scroll.currentOffset("list") == nil)
    }
}

@Suite("Focus engine: pointer desktop semantics")
struct MUIFocusDesktopTests {

    @Test func hoverPressAndPerWidgetActions() {
        let focus = MUIFocusEngine()
        var fired: [String] = []
        focus.beginFrame()
        focus.register(id: "a", frame: MUIRect(x: 0, y: 0, width: 50, height: 20)) { fired.append("a") }
        focus.register(id: "b", frame: MUIRect(x: 0, y: 30, width: 50, height: 20)) { fired.append("b") }
        focus.endFrame()

        focus.send(.pointerMoved(MUIPoint(x: 10, y: 35)))
        #expect(focus.isHovered("b"))
        focus.send(.pointerDown(MUIPoint(x: 10, y: 35)))
        #expect(focus.isPressed("b"))
        focus.send(.pointerUp(MUIPoint(x: 10, y: 35)))
        #expect(fired == ["b"])
        #expect(!focus.focusVisible)

        // Released somewhere else: no action.
        focus.send(.pointerDown(MUIPoint(x: 10, y: 5)))
        focus.send(.pointerUp(MUIPoint(x: 10, y: 35)))
        #expect(fired == ["b"])

        focus.pointerExited()
        #expect(focus.hoveredID == nil)

        // Keyboard: focus becomes visible and confirm runs the action.
        focus.send(.move(.up))
        #expect(focus.focusVisible)
        #expect(focus.isFocused("a"))
        focus.send(.confirm)
        #expect(fired == ["b", "a"])
    }

    @Test func clippedRegistrationsAreCutAndDropped() {
        let focus = MUIFocusEngine()
        focus.beginFrame()
        focus.pushClip(MUIRect(x: 0, y: 0, width: 100, height: 100))
        focus.register(id: "partly", frame: MUIRect(x: 0, y: 80, width: 100, height: 40))
        focus.register(id: "hidden", frame: MUIRect(x: 0, y: 150, width: 100, height: 40))
        focus.popClip()
        focus.endFrame()

        #expect(focus.frame(of: "partly") == MUIRect(x: 0, y: 80, width: 100, height: 20))
        #expect(focus.frame(of: "hidden") == nil)
        focus.send(.pointerMoved(MUIPoint(x: 10, y: 110)))   // the clipped-off part
        #expect(focus.hoveredID == nil)
    }
}

@Suite("Text fitting")
struct MUITextFittingTests {
    // Standalone contexts measure count × size × 0.55 (10pt → 5.5 per char).
    private let context = MUIContext(viewportSize: MUISize(width: 100, height: 100), theme: .game)
    private let font = MUIFont.system(pointSize: 10)

    @Test func truncatesToWidth() {
        #expect(context.truncate("short", font: font, maxWidth: 100) == "short")
        let tail = context.truncate("The Lord of the Rings", font: font, maxWidth: 55)
        #expect(tail.hasSuffix("…"))
        #expect(context.measureText(tail, font) <= 55)
        let middle = context.truncate("Movies/Some Folder/poster.jpg", font: font, maxWidth: 66, mode: .middle)
        #expect(middle.hasPrefix("Mov") && middle.hasSuffix("jpg") && middle.contains("…"))
        #expect(context.measureText(middle, font) <= 66)
    }

    @Test func wrapsWords() {
        let lines = context.wrap("one two three four", font: font, maxWidth: 45)   // 8 chars per line
        #expect(lines == ["one two", "three", "four"])
    }
}

@Suite("Desktop rendering")
struct MUIDesktopRenderTests {

    private struct BGRA: Equatable {
        var b: UInt8, g: UInt8, r: UInt8, a: UInt8
    }

    private func render(_ scene: MUIScene, width: Int, height: Int,
                        scale: Float = 1) throws -> [BGRA]? {
        guard let device = MTLCreateSystemDefaultDevice() else { return nil }
        let renderer = try #require(MUIRenderer(device: device))
        renderer.contentScale = scale
        renderer.sceneProvider = { _ in scene }
        let image = try #require(renderer.renderImage(size: MUISize(width: Float(width), height: Float(height))))
        var pixels = [BGRA](repeating: BGRA(b: 0, g: 0, r: 0, a: 0), count: width * height)
        let bitmapInfo = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        pixels.withUnsafeMutableBytes { buffer in
            // Read back in the image's own space so no color conversion happens.
            let context = CGContext(data: buffer.baseAddress, width: width, height: height,
                                    bitsPerComponent: 8, bytesPerRow: width * 4,
                                    space: image.colorSpace ?? CGColorSpaceCreateDeviceRGB(),
                                    bitmapInfo: bitmapInfo)
            context?.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        return pixels
    }

    private func solid(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, size: Int = 8) -> CGImage? {
        let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        context?.setFillColor(red: r, green: g, blue: b, alpha: 1)
        context?.fill(CGRect(x: 0, y: 0, width: size, height: size))
        return context?.makeImage()
    }

    @Test("content scale lays out in points")
    func retinaScale() throws {
        let scene = MUIScene {
            MUIPanel(id: "p", frame: MUIRect(x: 0, y: 0, width: 50, height: 50),
                     style: .custom(color: MUIColor(r: 1, g: 0, b: 0), borderWidth: 0, borderColor: .clear),
                     cornerRadius: 0)
        }
        guard let pixels = try render(scene, width: 200, height: 200, scale: 2) else { return }
        #expect(pixels[90 * 200 + 90].r > 200)    // 50 points = 100 pixels
        #expect(pixels[110 * 200 + 110].a == 0)
    }

    @Test("clip limits drawing and layers reorder kinds")
    func clipAndLayers() throws {
        let red = MUIPanel.Style.custom(color: MUIColor(r: 1, g: 0, b: 0), borderWidth: 0, borderColor: .clear)
        let blue = MUIPanel.Style.custom(color: MUIColor(r: 0, g: 0, b: 1), borderWidth: 0, borderColor: .clear)
        let scene = MUIScene {
            MUIClip(id: "clip", rect: MUIRect(x: 0, y: 0, width: 100, height: 100)) {
                MUIPanel(id: "big", frame: MUIRect(x: 0, y: 0, width: 200, height: 200), style: red, cornerRadius: 0)
            }
            MUIText(id: "t", "MMMM", font: .system(pointSize: 60), position: MUIPoint(x: 110, y: 170))
            MUILayer(id: "over") {
                MUIPanel(id: "cover", frame: MUIRect(x: 100, y: 100, width: 100, height: 100),
                         style: blue, cornerRadius: 0)
            }
        }
        guard let pixels = try render(scene, width: 200, height: 200) else { return }
        #expect(pixels[50 * 200 + 50].r > 200)              // inside the clip
        #expect(pixels[50 * 200 + 150].a == 0)              // clipped off
        // The text sits under the later layer's panel: only blue there.
        // (Inset past the panel's anti-aliased edge.)
        let covered = (102..<198).flatMap { y in (102..<198).map { pixels[y * 200 + $0] } }
        let notBlue = covered.filter { !($0.b > 200 && $0.r < 30 && $0.g < 30) }
        #expect(notBlue.isEmpty, "\(notBlue.count) pixels show through, e.g. \(String(describing: notBlue.first))")
    }

    @Test("images draw, fill-crop, and template-tint")
    func images() throws {
        let redImage = try #require(solid(1, 0, 0))
        let scene = MUIScene {
            MUIImage(id: "photo", .image(redImage, key: "red"), frame: MUIRect(x: 0, y: 0, width: 50, height: 100),
                     contentMode: .fill)
            MUIImage(id: "icon", .image(redImage, key: "red"), frame: MUIRect(x: 100, y: 0, width: 50, height: 50),
                     tint: MUIColor(r: 0, g: 1, b: 0))
        }
        guard let pixels = try render(scene, width: 200, height: 100) else { return }
        let photo = pixels[50 * 200 + 25]
        #expect(photo.r > 240 && photo.g < 10)
        let icon = pixels[25 * 200 + 125]
        #expect(icon.g > 240 && icon.r < 10)
        #expect(pixels[75 * 200 + 125].a == 0)
    }

    @Test("characters outside the prebaked set are baked on demand")
    func unicodeGlyphs() throws {
        guard let device = MTLCreateSystemDefaultDevice() else { return }
        let atlas = try #require(MUIFontAtlas.make(device: device, font: .system(pointSize: 32), scale: 2))
        #expect(atlas.measure("éŌ·漢") > 0)
        #expect(atlas.glyphQuads(for: "Amélie", baselineAt: .zero).count == 6)

        let scene = MUIScene {
            MUIText(id: "t", "ééé", font: .system(pointSize: 40), position: MUIPoint(x: 10, y: 60))
        }
        guard let pixels = try render(scene, width: 200, height: 100) else { return }
        #expect(pixels.contains { $0.a > 128 })
    }

    @Test("scroll view clips content and shows an indicator")
    func scrollView() throws {
        guard let device = MTLCreateSystemDefaultDevice() else { return }
        let renderer = try #require(MUIRenderer(device: device))
        renderer.sceneProvider = { _ in
            MUIScene {
                MUIScrollView(id: "s", frame: MUIRect(x: 0, y: 0, width: 100, height: 100),
                              indicatorColor: MUIColor(r: 0, g: 1, b: 0)) { origin in
                    let rows: [any MUIWidget] = (0..<10).map { index in
                        MUIButton(id: MUIID("row\(index)"),
                                  frame: MUIRect(x: origin.x, y: origin.y + Float(index) * 30, width: 80, height: 30))
                    }
                    return (rows, 300)
                }
            }
        }
        _ = renderer.renderImage(size: MUISize(width: 100, height: 100))
        // Rows 0-3 are (partly) visible; row 4 starts at y=120.
        #expect(renderer.focus.frame(of: "row3") != nil)
        #expect(renderer.focus.frame(of: "row4") == nil)

        #expect(renderer.scroll.scroll(by: 150, at: MUIPoint(x: 10, y: 10)))
        _ = renderer.renderImage(size: MUISize(width: 100, height: 100))
        #expect(renderer.focus.frame(of: "row0") == nil)
        #expect(renderer.focus.frame(of: "row5") != nil)
    }

    @Test func imageInstanceLayout() {
        #expect(MemoryLayout<MUIImageInstance>.stride == 64)
        #expect(MemoryLayout<MUIImageInstance>.offset(of: \.uvRect) == 16)
        #expect(MemoryLayout<MUIImageInstance>.offset(of: \.tint) == 32)
        #expect(MemoryLayout<MUIImageInstance>.offset(of: \.cornerRadius) == 48)
        #expect(MemoryLayout<MUIImageInstance>.offset(of: \.opacity) == 56)
    }
}
