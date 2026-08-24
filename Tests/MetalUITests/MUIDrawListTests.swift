//
//  MUIDrawListTests.swift
//  MetalUITests
//
//  Draw list accumulation, clip balance, and widget emission — GPU-free.
//

import Testing
@testable import MetalUI

@Suite("MUIDrawList")
struct MUIDrawListTests {

    @Test func commandOrderIsPreserved() {
        var list = MUIDrawList()
        list.addPanel(MUIPanelCmd(rect: .zero, cornerRadius: 16, color: .black))
        list.addText(MUITextCmd(text: "hi", font: .system(pointSize: 32),
                                position: .zero, color: .white))
        list.addIndicator(MUIIndicatorCmd(rect: .zero, cornerRadius: 8, color: .white))

        #expect(list.commands.count == 3)
        guard case .panel = list.commands[0],
              case .text = list.commands[1],
              case .indicator = list.commands[2] else {
            Issue.record("unexpected command order")
            return
        }
    }

    @Test func emptyTextIsDropped() {
        var list = MUIDrawList()
        list.addText(MUITextCmd(text: "", font: .system(pointSize: 32),
                                position: .zero, color: .white))
        #expect(list.isEmpty)
    }

    @Test func clipBalance() {
        var list = MUIDrawList()
        list.pushClip(MUIRect(x: 0, y: 0, width: 10, height: 10))
        #expect(list.clipDepth == 1)
        list.pushClip(MUIRect(x: 0, y: 0, width: 5, height: 5))
        #expect(list.clipDepth == 2)
        list.popClip()
        list.popClip()
        #expect(list.clipDepth == 0)
        #expect(list.commands.count == 4)
        guard case .clip(let last) = list.commands[3] else {
            Issue.record("expected clip command")
            return
        }
        #expect(last == nil)   // pop encodes as nil
    }

    @Test func removeAllResetsClipDepth() {
        var list = MUIDrawList()
        list.pushClip(MUIRect(x: 0, y: 0, width: 10, height: 10))
        list.removeAll()
        #expect(list.isEmpty)
        #expect(list.clipDepth == 0)
    }

    @Test func panelWidgetEmitsThemeChrome() {
        let context = MUIContext(viewportSize: MUISize(width: 1000, height: 1000),
                                 theme: .game)
        let frame = MUIRect(x: 10, y: 10, width: 480, height: 620)

        var list = MUIDrawList()
        MUIPanel(id: "main", frame: frame).emit(into: &list, context: context)
        MUIPanel(id: "sub", frame: frame, style: .subWindow).emit(into: &list, context: context)

        guard case .panel(let plain) = list.commands[0],
              case .panel(let sub) = list.commands[1] else {
            Issue.record("expected two panel commands")
            return
        }
        #expect(plain.rect == frame)
        #expect(plain.color == MUITheme.game.panelColor)
        #expect(plain.borderWidth == 0)
        #expect(plain.cornerRadius == MUIMenuMetrics.basePanelCornerRadius)

        #expect(sub.borderWidth == MUIMenuMetrics.baseSubWindowBorderWidth)
        #expect(sub.borderColor == MUITheme.game.borderColor)
    }

    @Test func panelWidgetScaledOverrides() {
        let context = MUIContext(viewportSize: MUISize(width: 1000, height: 1000),
                                 theme: .game)
        var list = MUIDrawList()
        MUIPanel(id: "sub", frame: .zero, style: .subWindow,
                 cornerRadius: 8.5, borderWidth: 4.25).emit(into: &list, context: context)
        guard case .panel(let cmd) = list.commands[0] else {
            Issue.record("expected panel command")
            return
        }
        #expect(cmd.cornerRadius == 8.5)
        #expect(cmd.borderWidth == 4.25)
    }

    @Test func textWidgetFallsBackToTheme() {
        let theme = MUITheme.game
        let context = MUIContext(viewportSize: MUISize(width: 1000, height: 1000), theme: theme)
        var list = MUIDrawList()
        MUIText(id: "label", "Inventory", position: MUIPoint(x: 5, y: 5))
            .emit(into: &list, context: context)
        guard case .text(let cmd) = list.commands[0] else {
            Issue.record("expected text command")
            return
        }
        #expect(cmd.font == theme.bodyFont)
        #expect(cmd.color == theme.textColor)
    }

    @Test func sceneBuilderCollectsWidgets() {
        let showHint = true
        let scene = MUIScene {
            MUIPanel(id: "a", frame: .zero)
            if showHint {
                MUIText(id: "b", "hint", position: .zero)
            }
            for i in 0..<2 {
                MUIPanel(id: MUIID("row-\(i)"), frame: .zero)
            }
        }
        #expect(scene.widgets.count == 4)
        #expect(scene.widgets[1].id == "b")
        #expect(scene.widgets[3].id == "row-1")
    }
}
