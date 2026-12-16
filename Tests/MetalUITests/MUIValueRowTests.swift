//
//  MUIValueRowTests.swift
//  MetalUITests
//
//  MUIValueRow layout: the value keeps its full width at the trailing edge,
//  the label takes what's left (after the optional swatch) and truncates.
//  The default context measures 0.55 × point size per character.
//

import Testing
@testable import MetalUI

@Suite("Value row")
@MainActor
struct MUIValueRowTests {

    private func emit(_ row: MUIValueRow) -> (panels: [MUIPanelCmd], texts: [MUITextCmd]) {
        let context = MUIContext(viewportSize: MUISize(width: 300, height: 100), theme: .game,
                                 store: MUIRetainedStore(), focus: MUIFocusEngine())
        var list = MUIDrawList()
        row.emit(into: &list, context: context)
        let panels = list.commands.compactMap { if case .panel(let cmd) = $0 { cmd } else { nil } }
        let texts = list.commands.compactMap { if case .text(let cmd) = $0 { cmd } else { nil } }
        return (panels, texts)
    }

    @Test func valueIsTrailingAndLabelFollowsTheSwatch() throws {
        let (panels, texts) = emit(MUIValueRow(id: "r", frame: MUIRect(x: 10, y: 0, width: 200, height: 18),
                                               label: "Wired", value: "2.9 GB",
                                               swatch: MUIColor(r: 1, g: 0, b: 0)))
        #expect(panels.count == 1)                                  // the swatch dot
        #expect(panels[0].color == MUIColor(r: 1, g: 0, b: 0))
        #expect(texts.count == 2)
        let value = try #require(texts.first { $0.text == "2.9 GB" })
        #expect(value.hAlign == .trailing)
        #expect(value.position.x == 210)
        let label = try #require(texts.first { $0.text == "Wired" })
        #expect(label.position.x == 10 + MUIValueRow.swatchSize + MUIValueRow.swatchSpacing)
        #expect(label.position.y == 9)                              // centered in the row
    }

    @Test func longLabelTruncatesButValueStaysWhole() {
        // Value "7.4 GB": 6 × 6.6 = 39.6 → 41 pt. Label gets 100 − 41 − 8 = 51 pt.
        let (panels, texts) = emit(MUIValueRow(id: "r", frame: MUIRect(x: 0, y: 0, width: 100, height: 18),
                                               label: "A very long label that cannot fit", value: "7.4 GB"))
        #expect(panels.isEmpty)
        #expect(texts.contains { $0.text == "7.4 GB" })
        let label = texts.first { $0.text != "7.4 GB" }
        #expect(label?.text.hasSuffix("…") == true)
        #expect(Float(label?.text.count ?? 99) * 6.6 <= 51)
    }

    @Test func noRoomDropsTheLabel() {
        let (_, texts) = emit(MUIValueRow(id: "r", frame: MUIRect(x: 0, y: 0, width: 30, height: 18),
                                          label: "Label", value: "100%"))
        #expect(texts.map(\.text) == ["100%"])
    }
}
