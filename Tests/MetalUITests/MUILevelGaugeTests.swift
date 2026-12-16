//
//  MUILevelGaugeTests.swift
//  MetalUITests
//
//  MUILevelGauge (outline + inset fill) and MUIStackedText (one character
//  per line), plus outline-only crisp panels.
//

import Testing
@testable import MetalUI

@Suite("Level gauge and stacked text")
@MainActor
struct MUILevelGaugeTests {

    private let context = MUIContext(viewportSize: MUISize(width: 100, height: 40), theme: .game,
                                     store: MUIRetainedStore(), focus: MUIFocusEngine())

    private func emit(_ widget: any MUIWidget) -> (panels: [MUIPanelCmd], texts: [MUITextCmd]) {
        var list = MUIDrawList()
        widget.emit(into: &list, context: context)
        let panels = list.commands.compactMap { if case .panel(let cmd) = $0 { cmd } else { nil } }
        let texts = list.commands.compactMap { if case .text(let cmd) = $0 { cmd } else { nil } }
        return (panels, texts)
    }

    @Test func outlineOnlyCrispPanelKeepsItsBorder() {
        var list = MUIDrawList()
        let red = MUIColor(r: 1, g: 0, b: 0)
        list.addCrispPanel(MUIRect(x: 0, y: 0, width: 10, height: 18), cornerRadius: 3, color: .clear,
                           context: context, borderWidth: 1, borderColor: red)
        let panels = list.commands.compactMap { if case .panel(let cmd) = $0 { cmd } else { nil } }
        #expect(panels.count == 1)
        #expect(panels[0].color == .clear)
        #expect(panels[0].borderColor == red)
        #expect(panels[0].borderWidth == 1 + context.pixel / 2)   // widened with the half-pixel outset
        // Clear fill and no border: nothing to draw.
        var empty = MUIDrawList()
        empty.addCrispPanel(MUIRect(x: 0, y: 0, width: 10, height: 18), color: .clear, context: context)
        #expect(empty.commands.isEmpty)
    }

    @Test func gaugeFillSitsInsideTheOutlineAndRisesFromTheBottom() throws {
        let blue = MUIColor(r: 0, g: 0, b: 1)
        let gauge = MUILevelGauge(id: "g", frame: MUIRect(x: 0, y: 0, width: 10, height: 20), value: 0.5,
                                  color: blue, outlineColor: MUIColor(r: 1, g: 1, b: 1), outlineWidth: 1,
                                  inset: 1)
        #expect(gauge.fillFrame(context: context) == MUIRect(x: 2, y: 2, width: 6, height: 16))
        let (panels, _) = emit(gauge)
        #expect(panels.first?.borderWidth ?? 0 > 0)               // the outline comes first
        let fill = try #require(panels.first { $0.color == blue })
        let half = context.pixel / 2
        // Half of the 16 pt fill, anchored to the fill's bottom (18), before the half-pixel growth.
        #expect(fill.rect.maxY - half == 18)
        #expect(fill.rect.height - 2 * half == 8)
    }

    @Test func emptyGaugeDrawsOnlyTheOutline() {
        let (panels, _) = emit(MUILevelGauge(id: "g", frame: MUIRect(x: 0, y: 0, width: 10, height: 20), value: 0,
                                             color: MUIColor(r: 0, g: 0, b: 1),
                                             outlineColor: MUIColor(r: 1, g: 1, b: 1)))
        #expect(panels.count == 1)
    }

    @Test func stackedTextPutsOneCharacterPerLine() {
        let label = MUIStackedText(id: "s", "CPU", in: MUIRect(x: 0, y: 1, width: 7, height: 21))
        let (_, texts) = emit(label)
        #expect(texts.map(\.text) == ["C", "P", "U"])
        #expect(texts.map(\.position.y) == [4.5, 11.5, 18.5])
        #expect(texts.allSatisfy { $0.position.x == 3.5 && $0.hAlign == .center })
    }
}
