//
//  MUISettingsControlsTests.swift
//  MetalUITests
//
//  MUISegmentedControl (layout, one focus target per segment, clicks pick
//  a segment) and MUIWindow (content hosting, Esc / ⌘W close with onClose).
//  Window checks skip without a Metal device.
//

#if os(macOS)
import AppKit
import Metal
import MetalKit
import Testing
@testable import MetalUI

@Suite("Settings controls", .serialized)
@MainActor
struct MUISettingsControlsTests {

    @Test func segmentedControlLaysOutAndPicks() {
        let focus = MUIFocusEngine()
        let context = MUIContext(viewportSize: MUISize(width: 300, height: 100), theme: .game,
                                 store: MUIRetainedStore(), focus: focus)
        var picked: [Int] = []
        let control = MUISegmentedControl(id: "seg", frame: MUIRect(x: 10, y: 10, width: 240, height: 24),
                                          segments: ["Bars", "Graph", "Text"], selectedIndex: 0) { picked.append($0) }
        #expect(control.segmentFrame(1) == MUIRect(x: 90, y: 10, width: 80, height: 24))

        var list = MUIDrawList()
        focus.beginFrame()
        control.emit(into: &list, context: context)
        focus.endFrame()
        let texts = list.commands.compactMap { if case .text(let cmd) = $0 { cmd.text } else { nil } }
        #expect(texts == ["Bars", "Graph", "Text"])

        // Click the third segment.
        focus.send(.pointerMoved(MUIPoint(x: 220, y: 20)))
        focus.send(.pointerDown(MUIPoint(x: 220, y: 20)))
        focus.send(.pointerUp(MUIPoint(x: 220, y: 20)))
        #expect(picked == [2])
    }

    @Test func disabledSegmentedControlIgnoresClicks() {
        let focus = MUIFocusEngine()
        let context = MUIContext(viewportSize: MUISize(width: 300, height: 100), theme: .game,
                                 store: MUIRetainedStore(), focus: focus)
        var picked: [Int] = []
        let control = MUISegmentedControl(id: "seg", frame: MUIRect(x: 0, y: 0, width: 200, height: 24),
                                          segments: ["A", "B"], selectedIndex: 0, isEnabled: false) { picked.append($0) }
        var list = MUIDrawList()
        focus.beginFrame()
        control.emit(into: &list, context: context)
        focus.endFrame()
        focus.send(.pointerDown(MUIPoint(x: 150, y: 12)))
        focus.send(.pointerUp(MUIPoint(x: 150, y: 12)))
        #expect(picked.isEmpty)
    }

    @Test func windowHostsSceneAndClosesOnEscape() throws {
        guard MTLCreateSystemDefaultDevice() != nil else { return }
        let window = try #require(MUIWindow(title: "Settings", size: NSSize(width: 320, height: 200)))
        #expect(window.title == "Settings")
        #expect(window.contentView?.frame.size == NSSize(width: 320, height: 200))
        #expect(window.hostView.frame.size == NSSize(width: 320, height: 200))
        #expect(window.styleMask.contains(.titled) && window.styleMask.contains(.closable))

        var closes = 0
        window.onClose = { closes += 1 }
        window.orderFront(nil)
        let escape = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                                                   timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                                   characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}",
                                                   isARepeat: false, keyCode: 53))
        window.sendEvent(escape)
        #expect(!window.isVisible)
        #expect(closes == 1)

        window.orderFront(nil)
        let commandW = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command,
                                                     timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                                     characters: "w", charactersIgnoringModifiers: "w",
                                                     isARepeat: false, keyCode: 13))
        window.sendEvent(commandW)
        #expect(!window.isVisible)
        #expect(closes == 2)
    }
}
#endif
