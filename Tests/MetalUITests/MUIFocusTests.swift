//
//  MUIFocusTests.swift
//  MetalUITests
//
//  Focus engine: spatial navigation, pointer hit-testing, activation,
//  frame lifecycle — GPU-free.
//

import Testing
@testable import MetalUI

@Suite("MUIFocusEngine")
struct MUIFocusTests {

    /// 2×2 grid of focusables:
    ///   a(0,0)   b(100,0)
    ///   c(0,100) d(100,100)
    private func makeGrid() -> MUIFocusEngine {
        let focus = MUIFocusEngine()
        focus.beginFrame()
        focus.register(id: "a", frame: MUIRect(x: 0, y: 0, width: 80, height: 40))
        focus.register(id: "b", frame: MUIRect(x: 100, y: 0, width: 80, height: 40))
        focus.register(id: "c", frame: MUIRect(x: 0, y: 100, width: 80, height: 40))
        focus.register(id: "d", frame: MUIRect(x: 100, y: 100, width: 80, height: 40))
        focus.endFrame()
        return focus
    }

    @Test func clippedRegionKeptForNavigationButNotHitTesting() {
        // A shelf card scrolled above the clip: ↑ from the row below still
        // reaches it, but a tap where it would be doesn't
        let focus = MUIFocusEngine()
        focus.beginFrame()
        focus.pushClip(MUIRect(x: 0, y: 100, width: 400, height: 300))
        focus.register(id: "shelf", frame: MUIRect(x: 0, y: 0, width: 80, height: 40), keepsWhenClipped: true)
        focus.register(id: "gone", frame: MUIRect(x: 200, y: 0, width: 80, height: 40))
        focus.register(id: "row", frame: MUIRect(x: 0, y: 150, width: 80, height: 40))
        focus.popClip()
        focus.endFrame()

        #expect(focus.frame(of: "gone") == nil)
        focus.focus("row")
        focus.send(.move(.up))
        #expect(focus.focusedID == "shelf")

        focus.send(.pointerDown(MUIPoint(x: 20, y: 20)))
        #expect(focus.pressedID == nil)
    }

    @Test func autoFocusesFirstOnCommit() {
        let focus = makeGrid()
        #expect(focus.focusedID == "a")
    }

    @Test func spatialNavigation() {
        let focus = makeGrid()
        focus.send(.move(.right))
        #expect(focus.focusedID == "b")
        focus.send(.move(.down))
        #expect(focus.focusedID == "d")
        focus.send(.move(.left))
        #expect(focus.focusedID == "c")
        focus.send(.move(.up))
        #expect(focus.focusedID == "a")
    }

    @Test func moveAtEdgeKeepsFocus() {
        let focus = makeGrid()
        focus.send(.move(.left))   // nothing left of "a"
        #expect(focus.focusedID == "a")
        focus.send(.move(.up))
        #expect(focus.focusedID == "a")
    }

    @Test func alignedNeighborBeatsDiagonal() {
        // From "a", moving right must pick "b" (aligned), not "d" (diagonal)
        let focus = makeGrid()
        focus.send(.move(.right))
        #expect(focus.focusedID == "b")
    }

    @Test func inConeNeighborBeatsCloserOffAxisItem() {
        // Two stacked tab rows: from "local", right must reach "network"
        // (210 to the right) — not "movies" in the row below, which is only
        // 15 to the right but 74 down (outside the 45° cone).
        let focus = MUIFocusEngine()
        focus.beginFrame()
        focus.register(id: "local", frame: MUIRect(center: MUIPoint(x: 855, y: 70),
                                                   size: MUISize(width: 210, height: 64)))
        focus.register(id: "network", frame: MUIRect(center: MUIPoint(x: 1065, y: 70),
                                                     size: MUISize(width: 210, height: 64)))
        focus.register(id: "movies", frame: MUIRect(center: MUIPoint(x: 870, y: 144),
                                                    size: MUISize(width: 180, height: 56)))
        focus.endFrame()

        focus.send(.move(.right))
        #expect(focus.focusedID == "network")
    }

    @Test func offAxisCandidateStillReachableWhenNothingInCone() {
        // Nothing in the cone → fall back to the best off-axis candidate
        let focus = MUIFocusEngine()
        focus.beginFrame()
        focus.register(id: "a", frame: MUIRect(x: 0, y: 0, width: 80, height: 40))
        focus.register(id: "low", frame: MUIRect(x: 60, y: 200, width: 80, height: 40))
        focus.endFrame()

        focus.send(.move(.right))
        #expect(focus.focusedID == "low")
    }

    @Test func confirmActivatesFocused() {
        let focus = makeGrid()
        var activated: MUIID?
        focus.onActivate = { activated = $0 }
        focus.send(.move(.right))
        focus.send(.confirm)
        #expect(activated == "b")
    }

    @Test func cancelFires() {
        let focus = makeGrid()
        var cancelled = false
        focus.onCancel = { cancelled = true }
        focus.send(.cancel)
        #expect(cancelled)
    }

    @Test func pointerTapActivates() {
        let focus = makeGrid()
        var activated: MUIID?
        focus.onActivate = { activated = $0 }
        focus.send(.pointerDown(MUIPoint(x: 140, y: 120)))   // inside "d"
        #expect(focus.focusedID == "d")
        focus.send(.pointerUp(MUIPoint(x: 145, y: 125)))     // still inside "d"
        #expect(activated == "d")
    }

    @Test func dragOffCancelsTap() {
        let focus = makeGrid()
        var activated: MUIID?
        focus.onActivate = { activated = $0 }
        focus.send(.pointerDown(MUIPoint(x: 140, y: 120)))   // down on "d"
        focus.send(.pointerUp(MUIPoint(x: 40, y: 20)))       // up on "a"
        #expect(activated == nil)
    }

    @Test func hoverFocusesButLeavingKeeps() {
        let focus = makeGrid()
        focus.send(.pointerMoved(MUIPoint(x: 110, y: 10)))   // over "b"
        #expect(focus.focusedID == "b")
        focus.send(.pointerMoved(MUIPoint(x: 500, y: 500)))  // over nothing
        #expect(focus.focusedID == "b")                       // focus persists
    }

    @Test func focusRecoversWhenWidgetDisappears() {
        let focus = makeGrid()
        focus.send(.move(.right))
        #expect(focus.focusedID == "b")

        focus.beginFrame()
        focus.register(id: "a", frame: MUIRect(x: 0, y: 0, width: 80, height: 40))
        focus.endFrame()                                      // "b" gone
        #expect(focus.focusedID == "a")
    }

    @Test func unhandledEventsForwarded() {
        let focus = makeGrid()
        var events: [MUIInputEvent] = []
        focus.onUnhandled = { events.append($0) }
        focus.send(.categoryNext)
        focus.send(.secondary)
        focus.send(.scroll(3))
        #expect(events.count == 3)
        guard case .categoryNext = events[0] else {
            Issue.record("expected categoryNext first")
            return
        }
    }

    @Test func focusChangeCallbackFires() {
        let focus = makeGrid()
        var changes: [MUIID?] = []
        focus.onFocusChange = { changes.append($0) }
        focus.send(.move(.right))
        focus.send(.move(.right))   // edge: no change, no callback
        #expect(changes == ["b"])
    }
}
