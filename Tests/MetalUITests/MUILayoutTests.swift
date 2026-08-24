//
//  MUILayoutTests.swift
//  MetalUITests
//
//  Within-panel layout: stacks, split, cursor — GPU-free.
//

import Testing
@testable import MetalUI

@Suite("MUILayout")
struct MUILayoutTests {

    let container = MUIRect(x: 100, y: 100, width: 200, height: 400)

    @Test func vstackCentered() {
        let rects = MUILayout.vstack(
            [MUISize(width: 100, height: 50), MUISize(width: 200, height: 30)],
            in: container, spacing: 10)
        #expect(rects[0] == MUIRect(x: 150, y: 100, width: 100, height: 50))   // centered on midX 200
        #expect(rects[1] == MUIRect(x: 100, y: 160, width: 200, height: 30))   // 100 + 50 + 10
    }

    @Test func vstackAlignment() {
        let sizes = [MUISize(width: 50, height: 20)]
        #expect(MUILayout.vstack(sizes, in: container, alignment: .leading)[0].minX == 100)
        #expect(MUILayout.vstack(sizes, in: container, alignment: .trailing)[0].maxX == 300)
    }

    @Test func hstackCentered() {
        let rects = MUILayout.hstack(
            [MUISize(width: 60, height: 100), MUISize(width: 40, height: 200)],
            in: container, spacing: 20)
        #expect(rects[0] == MUIRect(x: 100, y: 250, width: 60, height: 100))   // centered on midY 300
        #expect(rects[1] == MUIRect(x: 180, y: 200, width: 40, height: 200))   // 100 + 60 + 20
    }

    @Test func stackExtent() {
        let sizes = [MUISize(width: 10, height: 20), MUISize(width: 30, height: 40)]
        #expect(MUILayout.stackExtent(sizes, axis: .horizontal, spacing: 5) == 45)
        #expect(MUILayout.stackExtent(sizes, axis: .vertical, spacing: 5) == 65)
        #expect(MUILayout.stackExtent([], axis: .vertical, spacing: 5) == 0)
    }

    @Test func centered() {
        let r = MUILayout.centered(MUISize(width: 100, height: 100), in: container)
        #expect(r.center == container.center)
    }

    @Test func splitHorizontal() {
        // The two sub-window columns case
        let rects = MUILayout.split(MUIRect(x: 0, y: 0, width: 996, height: 620),
                                    into: 2, axis: .horizontal, spacing: 36)
        #expect(rects.count == 2)
        #expect(rects[0] == MUIRect(x: 0, y: 0, width: 480, height: 620))
        #expect(rects[1] == MUIRect(x: 516, y: 0, width: 480, height: 620))
    }

    @Test func splitVertical() {
        let rects = MUILayout.split(MUIRect(x: 0, y: 0, width: 100, height: 110),
                                    into: 3, axis: .vertical, spacing: 10)
        #expect(rects.count == 3)
        #expect(rects[0].height == 30)
        #expect(rects[2].minY == 80)
    }

    @Test func cursorRowsAndColumns() {
        var cursor = MUILayoutCursor(container)
        let header = cursor.row(50, gap: 10)
        #expect(header == MUIRect(x: 100, y: 100, width: 200, height: 50))
        #expect(cursor.remaining.minY == 160)

        let side = cursor.column(80, gap: 20)
        #expect(side == MUIRect(x: 100, y: 160, width: 80, height: 340))
        #expect(cursor.remaining.minX == 200)
        #expect(cursor.remaining.width == 100)

        cursor.space(40)
        #expect(cursor.remaining.minY == 200)
    }

    @Test func cursorClampsAtEmpty() {
        var cursor = MUILayoutCursor(MUIRect(x: 0, y: 0, width: 10, height: 10))
        _ = cursor.row(50)
        #expect(cursor.remaining.height == 0)   // never negative
    }
}
