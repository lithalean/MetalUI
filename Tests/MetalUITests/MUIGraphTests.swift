//
//  MUIGraphTests.swift
//  MetalUITests
//
//  MUIHistory (ring buffer), MUIGraph (stacked columns, right-aligned,
//  pixel-snapped) and MUIMeter (stacked fills): emitted geometry, plus one
//  offscreen pixel check. The pixel check skips without a Metal device.
//

import CoreGraphics
import Metal
import Testing
@testable import MetalUI

@Suite("Graph widgets")
@MainActor
struct MUIGraphTests {

    private func context(scale: Float = 1, viewport: MUISize = MUISize(width: 400, height: 200)) -> MUIContext {
        MUIContext(viewportSize: viewport, theme: .game, store: MUIRetainedStore(),
                   focus: MUIFocusEngine(), contentScale: scale)
    }

    /// The emitted panels, raw: crisp panels are grown by half a device pixel.
    private func rawPanels(_ widget: some MUIWidget, scale: Float = 1) -> [MUIPanelCmd] {
        var list = MUIDrawList()
        widget.emit(into: &list, context: context(scale: scale))
        return list.commands.compactMap { if case .panel(let cmd) = $0 { cmd } else { nil } }
    }

    /// The emitted panels in layout terms: the half-pixel growth that
    /// `addCrispPanel` adds is taken back out, so tests check the intended
    /// geometry.
    private func panels(_ widget: some MUIWidget, scale: Float = 1) -> [MUIPanelCmd] {
        let half = 1 / scale / 2
        return rawPanels(widget, scale: scale).map { cmd in
            var cmd = cmd
            cmd.rect = cmd.rect.insetBy(dx: half, dy: half)
            cmd.cornerRadius = max(cmd.cornerRadius - half, 0)
            return cmd
        }
    }

    // MARK: History

    @Test func historyKeepsNewestInOrder() {
        var history = MUIHistory<Float>(capacity: 3)
        #expect(history.isEmpty)
        #expect(history.last == nil)
        for value: Float in [1, 2] { history.append(value) }
        #expect(history.values == [1, 2])
        for value: Float in [3, 4, 5] { history.append(value) }
        #expect(history.isFull)
        #expect(history.count == 3)
        #expect(history.values == [3, 4, 5])
        #expect(history.last == 5)
        #expect(history.peak == 5)
        history.removeAll()
        #expect(history.isEmpty)
        history.append(7)
        #expect(history.values == [7])
    }

    // MARK: Graph

    @Test func graphColumnsAreRightAlignedAndStacked() {
        // 10 slots across 100 pt, two samples, two stacked series.
        let graph = MUIGraph(id: "g", frame: MUIRect(x: 0, y: 0, width: 100, height: 50),
                             series: [MUIGraphSeries([0.2, 0.4], color: .white),
                                      MUIGraphSeries([0.2, 0.1], color: .black)],
                             slots: 10)
        let cmds = panels(graph)
        #expect(cmds.count == 4)
        // Newest column hugs the right edge.
        let newest = cmds.filter { $0.rect.maxX == 100 }
        #expect(newest.count == 2)
        let bottom = newest.first { $0.color == .white }!
        let top = newest.first { $0.color == .black }!
        #expect(bottom.rect.maxY == 50)
        #expect(bottom.rect.height == 20)          // 0.4 × 50
        #expect(top.rect.maxY == bottom.rect.minY) // stacked, no seam
        #expect(top.rect.height == 5)              // 0.1 × 50
        // Older column sits one slot to the left.
        #expect(cmds.contains { $0.rect.minX == 80 && $0.rect.maxX == 90 })
    }

    @Test func graphClampsAndCleansValues() {
        let graph = MUIGraph(id: "g", frame: MUIRect(x: 0, y: 0, width: 30, height: 40),
                             series: [MUIGraphSeries([.nan, -1, 0.75], color: .white),
                                      MUIGraphSeries([0, 0, 0.75], color: .black)])
        let cmds = panels(graph)
        // NaN and negative draw nothing; 0.75 + 0.75 is clipped to the full height.
        #expect(cmds.count == 2)
        let total = cmds.map(\.rect.height).reduce(0, +)
        #expect(total == 40)
        #expect(cmds.allSatisfy { $0.rect.minY >= 0 })
    }

    @Test func graphSnapsToDevicePixels() {
        // 7 slots over 100 pt at 2× → fractional slot widths must land on half points.
        let graph = MUIGraph(id: "g", frame: MUIRect(x: 0.3, y: 0, width: 100, height: 33),
                             values: Array(repeating: 0.33, count: 7), color: .white)
        let cmds = panels(graph, scale: 2)
        #expect(cmds.count == 7)
        for cmd in cmds {
            for edge in [cmd.rect.minX, cmd.rect.maxX, cmd.rect.minY, cmd.rect.maxY] {
                #expect((edge * 2).rounded() == edge * 2)
            }
        }
        // Adjacent columns share edges (no seams, no overlap).
        let sorted = cmds.sorted { $0.rect.minX < $1.rect.minX }
        for (a, b) in zip(sorted, sorted.dropFirst()) {
            #expect(a.rect.maxX == b.rect.minX)
        }
    }

    @Test func graphBarsBackgroundAndGrid() {
        let graph = MUIGraph(id: "g", frame: MUIRect(x: 0, y: 0, width: 40, height: 20),
                             series: [MUIGraphSeries([1, 1], color: .white)], style: .bars(gap: 2),
                             slots: 4, background: .black, cornerRadius: 3, gridLines: [0.5])
        let cmds = panels(graph)
        #expect(cmds.first?.color == .black)        // background first
        #expect(cmds.first?.cornerRadius == 3)
        let grid = cmds.filter { $0.rect.height == 1 && $0.rect.width == 40 }
        #expect(grid.count == 1)
        let bars = cmds.filter { $0.color == .white }
        #expect(bars.count == 2)
        #expect(bars.allSatisfy { $0.rect.width == 8 })  // 10 pt slot − 2 pt gap
    }

    @Test func graphLongSeriesShowsNewestOnly() {
        let values = (0..<100).map { Float($0) / 100 }
        let graph = MUIGraph(id: "g", frame: MUIRect(x: 0, y: 0, width: 10, height: 100),
                             values: values, color: .white, slots: 10)
        let cmds = panels(graph)
        #expect(cmds.count == 10)
        let newest = cmds.first { $0.rect.maxX == 10 }!
        #expect(newest.rect.height == 99)
    }

    @Test func topBaselineHangsColumnsDown() {
        var graph = MUIGraph(id: "g", frame: MUIRect(x: 0, y: 10, width: 20, height: 40),
                             series: [MUIGraphSeries([0.25], color: .white),
                                      MUIGraphSeries([0.25], color: .black)], slots: 2)
        graph.baseline = .top
        let cmds = panels(graph)
        let first = cmds.first { $0.color == .white }!
        let second = cmds.first { $0.color == .black }!
        #expect(first.rect.minY == 10 && first.rect.height == 10)   // from the top edge down
        #expect(second.rect.minY == 20 && second.rect.height == 10) // stacked below it
    }

    @Test func niceMaximumSteps125() {
        #expect(MUIGraph.niceMaximum(0) == 1)
        #expect(MUIGraph.niceMaximum(0.5) == 1)                     // below the minimum
        #expect(MUIGraph.niceMaximum(1.2) == 2)
        #expect(MUIGraph.niceMaximum(3) == 5)
        #expect(MUIGraph.niceMaximum(7) == 10)
        #expect(MUIGraph.niceMaximum(10) == 10)
        #expect(MUIGraph.niceMaximum(1_300_000, minimum: 1024) == 2_000_000)
        #expect(MUIGraph.niceMaximum(.infinity) == 1)
    }

    @Test func mirroredGraphSplitsAtTheMiddle() {
        let graph = MUIMirroredGraph(id: "m", frame: MUIRect(x: 0, y: 0, width: 10, height: 40),
                                     upper: [MUIGraphSeries([1], color: .white)],
                                     lower: [MUIGraphSeries([0.5], color: .black)],
                                     slots: 1, axisColor: MUIColor(r: 1, g: 0, b: 0))
        let cmds = panels(graph)
        let up = cmds.first { $0.color == .white }!
        let down = cmds.first { $0.color == .black }!
        #expect(up.rect.minY == 0 && up.rect.maxY == 20)            // the whole upper half
        #expect(down.rect.minY == 20 && down.rect.maxY == 30)       // half of the lower half
        let axis = cmds.first { $0.color == MUIColor(r: 1, g: 0, b: 0) }!
        #expect(axis.rect.maxY == 20 && axis.rect.height == 1)
    }

    // MARK: Meter

    @Test func meterStacksSegments() {
        let meter = MUIMeter(id: "m", frame: MUIRect(x: 10, y: 0, width: 100, height: 6),
                             segments: [MUIGraphSeries([0.25], color: .white),
                                        MUIGraphSeries([0.5], color: .black)],
                             track: MUIColor(r: 1, g: 0, b: 0))
        let cmds = panels(meter)
        #expect(cmds.count == 3)
        #expect(cmds[0].rect.width == 100)            // track
        #expect(cmds[0].cornerRadius == 3)            // fully rounded
        #expect(cmds[1].color == .black)              // longest first…
        #expect(cmds[1].rect.width == 75)             // 0.25 + 0.5
        #expect(cmds[2].color == .white)              // …then the first segment on top
        #expect(cmds[2].rect.width == 25)
        #expect(cmds.allSatisfy { $0.rect.minX == 10 })
    }

    @Test func verticalMeterFillsFromBottomAndClamps() {
        let meter = MUIMeter(id: "m", frame: MUIRect(x: 0, y: 0, width: 8, height: 40),
                             value: 3, color: .white, axis: .vertical, maxValue: 2,
                             track: .clear)
        let cmds = panels(meter)
        #expect(cmds.count == 1)
        #expect(cmds[0].rect.height == 40)
        #expect(cmds[0].rect.maxY == 40)
    }

    // MARK: Bar chart

    @Test func barChartFittingWidthAndGroupFrames() {
        // 4 + 6 bars, 2 pt bars, 1 pt gaps, 3 pt group gap: 20 + 8 + 3.
        let width = MUIBarChart.fittingWidth(groupSizes: [4, 6], barWidth: 2)
        #expect(width == 31)
        let frames = MUIBarChart.groupFrames(in: MUIRect(x: 10, y: 4, width: width, height: 16),
                                             groupSizes: [4, 6])
        #expect(frames.count == 2)
        #expect(frames[0].minX == 10 && frames[0].width == 11)      // 4×2 + 3×1
        #expect(frames[1].minX == 24 && frames[1].width == 17)      // after the 3 pt gap; 6×2 + 5×1
        #expect(frames[1].maxX == 41)
        #expect(MUIBarChart.fittingWidth(groupSizes: [], barWidth: 2) == 0)
    }

    @Test func barChartDrawsTrackAndFillPerBar() {
        let frame = MUIRect(x: 0, y: 0, width: MUIBarChart.fittingWidth(groupSizes: [2, 3], barWidth: 2), height: 10)
        let chart = MUIBarChart(id: "c", frame: frame, groups: [[1, 0], [0.5, 0, 0]],
                                colors: [.white, .black], track: MUIColor(r: 1, g: 0, b: 0, a: 0.2))
        let cmds = panels(chart)
        let tracks = cmds.filter { $0.color == MUIColor(r: 1, g: 0, b: 0, a: 0.2) }
        #expect(tracks.count == 5)                     // every bar shows its track, even at 0
        #expect(tracks.allSatisfy { $0.rect.width == 2 && $0.rect.height == 10 })
        let fills = cmds.filter { $0.color == .white || $0.color == .black }
        #expect(fills.count == 2)                      // zero values draw no fill
        #expect(fills.contains { $0.color == .white && $0.rect.height == 10 && $0.rect.minX == 0 })
        #expect(fills.contains { $0.color == .black && $0.rect.height == 5 && $0.rect.minX == 8 })
        // Bars never overlap and stay inside the frame.
        let sorted = tracks.sorted { $0.rect.minX < $1.rect.minX }
        for (a, b) in zip(sorted, sorted.dropFirst()) { #expect(a.rect.maxX < b.rect.minX) }
        #expect(sorted.last!.rect.maxX <= frame.maxX)
    }

    @Test func barChartSnapsBarsToPixels() {
        // An awkward width at 2×: bar edges must still land on half points.
        let chart = MUIBarChart(id: "c", frame: MUIRect(x: 0.3, y: 0, width: 33.7, height: 16),
                                groups: [[0.3, 0.6, 0.9], [0.2, 0.4]], colors: [.white])
        for cmd in panels(chart, scale: 2) {
            #expect((cmd.rect.minX * 2).rounded() == cmd.rect.minX * 2)
            #expect((cmd.rect.maxX * 2).rounded() == cmd.rect.maxX * 2)
        }
    }

    // MARK: Crisp panels and rules

    @Test func crispPanelSnapsThenGrowsHalfAPixel() {
        var list = MUIDrawList()
        let ctx = context(scale: 2)
        list.addCrispPanel(MUIRect(x: 10.2, y: 4.9, width: 20, height: 0.6), cornerRadius: 2,
                           color: .white, context: ctx)
        list.addCrispPanel(MUIRect(x: 0, y: 0, width: 0.2, height: 10), color: .white, context: ctx)  // snaps away
        list.addCrispPanel(MUIRect(x: 0, y: 0, width: 10, height: 10), color: .clear, context: ctx)   // invisible
        let cmds = list.commands.compactMap { if case .panel(let cmd) = $0 { cmd } else { nil } }
        #expect(cmds.count == 1)
        // Snapped to 10…30 × 5…5.5, then grown by 0.25 pt (half a pixel at 2×).
        #expect(cmds[0].rect == MUIRect(x: 9.75, y: 4.75, width: 20.5, height: 1))
        #expect(cmds[0].cornerRadius == 0.5)   // 2 + 0.25, clamped to half the height
    }

    @Test func ruleIsOneDevicePixel() {
        let rule = MUIRule(id: "r", origin: MUIPoint(x: 4, y: 10.3), length: 50, color: .white)
        let at2x = panels(rule, scale: 2)
        #expect(at2x.count == 1)
        #expect(at2x[0].rect == MUIRect(x: 4, y: 10.5, width: 50, height: 0.5))
        let vertical = panels(MUIRule(id: "v", origin: MUIPoint(x: 3, y: 0), length: 8, axis: .vertical,
                                      color: .white, thickness: 2))
        #expect(vertical[0].rect == MUIRect(x: 3, y: 0, width: 2, height: 8))
    }

    // MARK: Pixels

    /// Renders a scene offscreen at `scale` and returns a pixel reader
    /// (x, y in device pixels from the top-left) giving (red, alpha).
    private func render(width: Int, height: Int, scale: Float = 1,
                        _ scene: @escaping (MUIContext) -> MUIScene) throws -> ((Int, Int) -> (r: UInt8, a: UInt8))? {
        guard let device = MTLCreateSystemDefaultDevice() else { return nil }
        let renderer = try #require(MUIRenderer(device: device))
        renderer.contentScale = scale
        renderer.sceneProvider = scene
        let image = try #require(renderer.renderImage(size: MUISize(width: Float(width), height: Float(height))))
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let context = try #require(CGContext(data: &bytes, width: width, height: height, bitsPerComponent: 8,
                                             bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let pixels = bytes
        return { x, y in
            let i = (y * width + x) * 4
            return (pixels[i], pixels[i + 3])
        }
    }

    @Test func graphRendersColumnsOffscreen() throws {
        guard let pixel = try render(width: 40, height: 20, { _ in
            MUIScene {
                MUIGraph(id: "g", frame: MUIRect(x: 0, y: 0, width: 40, height: 20),
                         values: [0, 1], color: MUIColor(r: 1, g: 0, b: 0), slots: 2)
            }
        }) else { return }
        #expect(pixel(30, 10).a > 240)   // newest column (value 1) filled
        #expect(pixel(30, 10).r > 200)
        #expect(pixel(10, 10).a == 0)    // older column (value 0) empty
    }

    /// The point of `addCrispPanel`: hairlines and shared edges draw at full
    /// alpha with nothing bleeding past them (plain panels give ~64 here).
    @Test(arguments: [Float(1), 2])
    func crispEdgesRenderAtFullCoverage(scale: Float) throws {
        let s = Int(scale)
        guard let pixel = try render(width: 40 * s, height: 20 * s, scale: scale, { _ in
            MUIScene {
                MUIRule(id: "r", origin: MUIPoint(x: 2, y: 4), length: 10, color: .white)
                MUIGraph(id: "g", frame: MUIRect(x: 20, y: 0, width: 20, height: 20),
                         values: [1, 1, 1, 1], color: MUIColor(r: 1, g: 0, b: 0), slots: 4)
            }
        }) else { return }
        #expect(pixel(6 * s, 4 * s).a == 255)       // the hairline
        #expect(pixel(6 * s, 4 * s - 1).a == 0)     // nothing above…
        #expect(pixel(6 * s, 4 * s + 1).a == 0)     // …or below it
        for x in (20 * s)..<(40 * s) {              // no seams between columns
            #expect(pixel(x, 10 * s).a == 255)
        }
        #expect(pixel(20 * s - 1, 10 * s).a == 0)   // no bleed past the graph
    }
}
