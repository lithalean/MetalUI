//
//  MUIChangeDetectionTests.swift
//  MetalUITests
//
//  MUIDrawList.drawsSame and MUIRenderer.renderImageIfChanged: identical
//  frames are recognized and skipped; any change in commands or size, and
//  any image or custom content, renders. GPU checks skip without Metal.
//

import CoreGraphics
import Metal
import Testing
@testable import MetalUI

@Suite("Change detection")
@MainActor
struct MUIChangeDetectionTests {

    private func list(color: MUIColor = .white, text: String = "42%") -> MUIDrawList {
        var list = MUIDrawList()
        list.addPanel(MUIPanelCmd(rect: MUIRect(x: 0, y: 0, width: 10, height: 10), cornerRadius: 2, color: color))
        list.addText(MUITextCmd(text: text, font: .system(pointSize: 12, weight: .regular),
                                position: MUIPoint(x: 1, y: 2), color: .white))
        return list
    }

    @Test func drawListsCompareCommandByCommand() {
        #expect(list().drawsSame(as: list()))
        #expect(!list().drawsSame(as: list(color: .black)))
        #expect(!list().drawsSame(as: list(text: "43%")))
        var longer = list()
        longer.addPanel(MUIPanelCmd(rect: MUIRect(x: 0, y: 0, width: 1, height: 1), cornerRadius: 0, color: .white))
        #expect(!list().drawsSame(as: longer))
        #expect(MUIDrawList().drawsSame(as: MUIDrawList()))
    }

    @Test func rendererSkipsUnchangedFrames() throws {
        guard let device = MTLCreateSystemDefaultDevice() else { return }
        let renderer = try #require(MUIRenderer(device: device))
        var color = MUIColor.white
        var builds = 0
        renderer.sceneProvider = { _ in
            builds += 1
            return MUIScene {
                MUIPanel(id: "p", frame: MUIRect(x: 0, y: 0, width: 8, height: 8),
                         style: .custom(color: color, borderWidth: 0, borderColor: .clear), cornerRadius: 0)
            }
        }
        let size = MUISize(width: 16, height: 16)
        func isImage(_ frame: MUIRenderer.OffscreenFrame) -> Bool {
            if case .image = frame { true } else { false }
        }
        func isUnchanged(_ frame: MUIRenderer.OffscreenFrame) -> Bool {
            if case .unchanged = frame { true } else { false }
        }
        #expect(isImage(renderer.renderImageIfChanged(size: size)))
        #expect(isUnchanged(renderer.renderImageIfChanged(size: size)))
        #expect(builds == 2)                                       // the scene is still built
        color = .black
        #expect(isImage(renderer.renderImageIfChanged(size: size)))    // new commands
        #expect(isImage(renderer.renderImageIfChanged(size: MUISize(width: 32, height: 32))))  // new size
        #expect(renderer.renderImage(size: size) != nil)            // resets the comparison…
        #expect(isImage(renderer.renderImageIfChanged(size: size)))    // …so this renders
    }

    /// The offscreen target is reused between same-size renders; a scene
    /// that draws nothing must still come out transparent, not as the
    /// previous frame.
    @Test func reusedTargetNeverShowsThePreviousFrame() throws {
        guard let device = MTLCreateSystemDefaultDevice() else { return }
        let renderer = try #require(MUIRenderer(device: device))
        var filled = true
        renderer.sceneProvider = { _ in
            filled ? MUIScene {
                MUIPanel(id: "p", frame: MUIRect(x: 0, y: 0, width: 8, height: 8),
                         style: .custom(color: .white, borderWidth: 0, borderColor: .clear), cornerRadius: 0)
            } : MUIScene()
        }
        func centerAlpha(_ image: CGImage) -> UInt8 {
            var bytes = [UInt8](repeating: 0, count: 8 * 8 * 4)
            let context = CGContext(data: &bytes, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 32,
                                    space: CGColorSpaceCreateDeviceRGB(),
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.draw(image, in: CGRect(x: 0, y: 0, width: 8, height: 8))
            return bytes[(4 * 8 + 4) * 4 + 3]
        }
        let size = MUISize(width: 8, height: 8)
        #expect(centerAlpha(try #require(renderer.renderImage(size: size))) == 255)
        filled = false
        #expect(centerAlpha(try #require(renderer.renderImage(size: size))) == 0)
    }
}
