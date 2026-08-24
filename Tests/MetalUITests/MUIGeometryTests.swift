//
//  MUIGeometryTests.swift
//  MetalUITests
//
//  Core geometry: rects, insets, anchors, containment — GPU-free.
//

import Testing
@testable import MetalUI

@Suite("MUIGeometry")
struct MUIGeometryTests {

    @Test func rectCenterInit() {
        let r = MUIRect(center: MUIPoint(x: 100, y: 50), size: MUISize(width: 40, height: 20))
        #expect(r.minX == 80)
        #expect(r.minY == 40)
        #expect(r.maxX == 120)
        #expect(r.maxY == 60)
        #expect(r.center == MUIPoint(x: 100, y: 50))
    }

    @Test func rectInsets() {
        let r = MUIRect(x: 0, y: 0, width: 100, height: 100)
        let inset = r.inset(by: MUIEdgeInsets(top: 10, leading: 20, bottom: 30, trailing: 40))
        #expect(inset == MUIRect(x: 20, y: 10, width: 40, height: 60))
        #expect(r.insetBy(dx: 5, dy: 10) == MUIRect(x: 5, y: 10, width: 90, height: 80))
    }

    @Test func rectContainment() {
        let r = MUIRect(x: 10, y: 10, width: 10, height: 10)
        #expect(r.contains(MUIPoint(x: 10, y: 10)))       // min edges inclusive
        #expect(r.contains(MUIPoint(x: 15, y: 15)))
        #expect(!r.contains(MUIPoint(x: 20, y: 15)))      // max edges exclusive
        #expect(!r.contains(MUIPoint(x: 5, y: 15)))
    }

    @Test func rectIntersection() {
        let a = MUIRect(x: 0, y: 0, width: 10, height: 10)
        #expect(a.intersects(MUIRect(x: 5, y: 5, width: 10, height: 10)))
        #expect(!a.intersects(MUIRect(x: 10, y: 0, width: 10, height: 10)))  // touching edges don't overlap
        #expect(!a.intersects(MUIRect(x: 20, y: 20, width: 5, height: 5)))
    }

    @Test func anchorPoints() {
        let r = MUIRect(x: 0, y: 0, width: 100, height: 50)
        #expect(MUIAnchor.topLeading.point(in: r) == MUIPoint(x: 0, y: 0))
        #expect(MUIAnchor.center.point(in: r) == MUIPoint(x: 50, y: 25))
        #expect(MUIAnchor.bottomTrailing.point(in: r) == MUIPoint(x: 100, y: 50))
        #expect(MUIAnchor.top.point(in: r) == MUIPoint(x: 50, y: 0))
        #expect(MUIAnchor.trailing.point(in: r) == MUIPoint(x: 100, y: 25))
    }

    @Test func anchorPlacement() {
        let container = MUIRect(x: 0, y: 0, width: 100, height: 100)
        let size = MUISize(width: 20, height: 10)
        // Anchored placement keeps the anchor points coincident.
        #expect(MUIAnchor.topLeading.rect(size: size, in: container)
                == MUIRect(x: 0, y: 0, width: 20, height: 10))
        #expect(MUIAnchor.center.rect(size: size, in: container)
                == MUIRect(x: 40, y: 45, width: 20, height: 10))
        #expect(MUIAnchor.bottomTrailing.rect(size: size, in: container)
                == MUIRect(x: 80, y: 90, width: 20, height: 10))
    }

    @Test func colorOpacity() {
        let c = MUIColor(r: 1, g: 0.5, b: 0, a: 0.8).opacity(0.5)
        #expect(c.a == 0.4)
        #expect(c.r == 1)
    }
}
