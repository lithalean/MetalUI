//
//  MUIPhase1GateTests.swift
//  MetalUITests
//
//  The Phase 1 gate (design doc §16): a category bar navigable by injected
//  MUIInputEvents, with animated selection. Drives the REAL renderer
//  offscreen with a deterministic frame delta: events → focus → activation
//  → the underline indicator glides to the new category — verified in
//  retained state and in actual pixels. Skips without a Metal device.
//

import Testing
import Metal
import CoreGraphics
import Foundation
@testable import MetalUI

@MainActor
private final class Phase1Harness {
    let renderer: MUIRenderer
    var selected = 0

    static let barFrame = MUIRect(x: 100, y: 100, width: 1200, height: 100)
    static let viewport = MUISize(width: 1400, height: 400)

    init?() {
        guard let device = MTLCreateSystemDefaultDevice(),
              let renderer = MUIRenderer(device: device) else { return nil }
        self.renderer = renderer
        renderer.fixedDeltaTime = 1.0 / 60.0
        renderer.sceneProvider = { [weak self] _ in
            guard let self else { return MUIScene() }
            return MUIScene {
                MUIPanel(id: "bar", frame: Self.barFrame)
                MUICategoryBar(
                    id: "categories",
                    frame: Self.barFrame,
                    items: (0..<4).map { MUICategoryItem(id: MUIID("c\($0)"), label: "Item \($0)") },
                    selectedIndex: self.selected)
            }
        }
        renderer.focus.onActivate = { [weak self] id in
            guard let self, id.raw.hasPrefix("c"),
                  let index = Int(id.raw.dropFirst()) else { return }
            self.selected = index
        }
    }

    /// Steps N frames through the real offscreen pipeline.
    @discardableResult
    func step(_ frames: Int = 1) -> [UInt8] {
        var pixels: [UInt8] = []
        for _ in 0..<frames {
            guard let image = renderer.renderImage(size: Self.viewport) else { continue }
            if let data = image.dataProvider?.data as Data? {
                pixels = [UInt8](data)
            }
        }
        return pixels
    }

    /// Brightness-weighted x centroid of the underline row band (the
    /// indicator is the only bright thing below the labels).
    func indicatorCentroidX(in pixels: [UInt8]) -> Float? {
        let width = Int(Self.viewport.width)
        let yBand = 170...185   // bar midY 150 + offset 28 ± indicator height
        var weightSum: Float = 0, weightedX: Float = 0
        for y in yBand {
            for x in 0..<width {
                let value = Float(pixels[(y * width + x) * 4 + 1])   // any channel; indicator is white
                if value > 150 {
                    weightSum += value
                    weightedX += value * Float(x)
                }
            }
        }
        return weightSum > 0 ? weightedX / weightSum : nil
    }
}

@Suite("Phase 1 gate: category bar navigable by injected input")
struct MUIPhase1GateTests {

    @Test("move + confirm changes selection; indicator glides in pixels")
    func gateDemo() throws {
        guard let harness = Phase1Harness() else { return }   // no Metal device
        let focus = harness.renderer.focus

        // Frame 1 registers focusables and auto-focuses the first item
        let initialPixels = harness.step()
        #expect(focus.focusedID == "c0")
        let startX = try #require(harness.indicatorCentroidX(in: initialPixels))

        // Inject gamepad navigation: two right, one confirm
        focus.send(.move(.right))
        #expect(focus.focusedID == "c1")
        focus.send(.move(.right))
        #expect(focus.focusedID == "c2")
        focus.send(.confirm)
        #expect(harness.selected == 2, "confirm must activate the focused category")

        // A few frames in: the underline is in flight toward cell 2
        let midPixels = harness.step(5)
        let midX = try #require(harness.indicatorCentroidX(in: midPixels))
        #expect(midX > startX + 20, "indicator should be moving right")

        // After a second of frames it has settled under cell 2
        let endPixels = harness.step(60)
        let endX = try #require(harness.indicatorCentroidX(in: endPixels))
        let cells = MUILayout.split(Phase1Harness.barFrame, into: 4, axis: .horizontal)
        #expect(abs(endX - cells[2].midX) < 4,
                "indicator should settle under cell 2 (got \(endX), want \(cells[2].midX))")

        // Retained store agrees with the pixels
        let storeX = try #require(harness.renderer.store.currentValue("categories.indicator", "x"))
        #expect(abs(storeX - cells[2].midX) < 1)
    }

    @Test("pointer tap selects a category directly")
    func pointerSelection() {
        guard let harness = Phase1Harness() else { return }
        let focus = harness.renderer.focus

        harness.step()   // register focusables
        let cells = MUILayout.split(Phase1Harness.barFrame, into: 4, axis: .horizontal)
        let target = cells[3].center

        focus.send(.pointerDown(target))
        focus.send(.pointerUp(target))
        #expect(harness.selected == 3)

        // The scene rebuilds from the new selection on the next frame
        harness.step()
        #expect(focus.focusedID == "c3")
    }

    @Test("category events reach the host unhandled")
    func categoryPaging() {
        guard let harness = Phase1Harness() else { return }
        let focus = harness.renderer.focus
        var received = 0
        focus.onUnhandled = { event in
            if case .categoryNext = event { received += 1 }
        }
        harness.step()
        focus.send(.categoryNext)
        #expect(received == 1)
    }
}
