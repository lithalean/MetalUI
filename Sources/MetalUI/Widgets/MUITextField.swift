//
//  MUITextField.swift
//  MetalUI
//
//  Single-line text input. The host owns an MUITextFieldModel (the text,
//  selection and callbacks); the widget draws it and registers it with the
//  focus engine. Activating the field (click, tap, confirm) starts editing;
//  hosts then route keyboard input through `MUIFocusEngine.sendText`.
//

import Foundation

/// Host-owned state of one text field.
public final class MUITextFieldModel {
    public fileprivate(set) var buffer: MUITextBuffer
    /// Select everything when editing starts (address-bar behavior).
    public var selectsAllOnEdit: Bool
    public var onChange: ((String) -> Void)?
    public var onSubmit: ((String) -> Void)?
    public var onCancel: (() -> Void)?

    /// Horizontal scroll keeping the caret visible (layout units).
    fileprivate var scrollX: Float = 0
    fileprivate var wasEditing = false
    /// Time of the last edit, so the caret stays solid while typing.
    fileprivate var lastEditTime: Double = 0

    public init(text: String = "", selectsAllOnEdit: Bool = false) {
        self.buffer = MUITextBuffer(text)
        self.selectsAllOnEdit = selectsAllOnEdit
    }

    public var text: String { buffer.text }

    /// Replaces the text programmatically (no `onChange`).
    public func setText(_ text: String) {
        guard text != buffer.text else { return }
        buffer.setText(text)
        scrollX = 0
    }

    /// Applies a command as if typed. `submit` / `cancel` call back and
    /// end editing on `focus`.
    public func handle(_ command: MUITextEditCommand, focus: MUIFocusEngine?) {
        switch command {
        case .submit:
            onSubmit?(buffer.text)
            focus?.endEditing()
        case .cancel:
            onCancel?()
            focus?.endEditing()
        default:
            if buffer.apply(command) { onChange?(buffer.text) }
            lastEditTime = 0   // re-stamped with frame time on next emit
        }
    }
}

public struct MUITextField: MUIWidget {
    public let id: MUIID
    public var frame: MUIRect
    public var model: MUITextFieldModel
    public var placeholder: String
    public var style: MUIControlStyle
    public var placeholderColor: MUIColor
    public var selectionColor: MUIColor

    public init(id: MUIID, frame: MUIRect, model: MUITextFieldModel, placeholder: String = "",
                style: MUIControlStyle = MUIControlStyle(background: MUIColor(r: 1, g: 1, b: 1, a: 0.08)),
                placeholderColor: MUIColor = MUIColor(r: 0.95, g: 0.95, b: 0.95, a: 0.4),
                selectionColor: MUIColor = MUIColor(r: 0.25, g: 0.55, b: 1, a: 0.45)) {
        self.id = id
        self.frame = frame
        self.model = model
        self.placeholder = placeholder
        self.style = style
        self.placeholderColor = placeholderColor
        self.selectionColor = selectionColor
    }

    public func emit(into list: inout MUIDrawList, context: MUIContext) {
        let focus = context.focus
        focus.register(id: id, frame: frame, textInput: { [model, weak focus] command in
            model.handle(command, focus: focus)
        }, selectedText: { [model] in model.buffer.selectedText })

        let editing = focus.editingID == id
        if editing && !model.wasEditing && model.selectsAllOnEdit {
            model.buffer.apply(.selectAll)
        }
        model.wasEditing = editing
        if model.lastEditTime == 0 { model.lastEditTime = context.time }

        // Field background, then a ring while editing (or keyboard-focused).
        let hovered = focus.isHovered(id)
        let hover = context.animate(id, "hover", to: hovered && !editing ? 1 : 0, curve: .easeOut(duration: 0.12))
        list.addPanel(MUIPanelCmd(rect: frame, cornerRadius: style.cornerRadius,
                                  color: style.background.mixed(with: style.hoverBackground, amount: hover),
                                  borderWidth: style.borderWidth, borderColor: style.borderColor))
        if editing || (focus.focusVisible && focus.isFocused(id)) {
            list.addPanel(MUIPanelCmd(rect: frame.insetBy(dx: -2, dy: -2), cornerRadius: style.cornerRadius + 2,
                                      color: .clear, borderWidth: 2, borderColor: style.focusRingColor))
        }

        let content = frame.insetBy(dx: style.padding, dy: 0)
        guard content.width > 0 else { return }
        let buffer = model.buffer
        let font = style.font
        let measure = { (offset: Int) in context.measureText(buffer.prefix(upTo: offset), font) }

        // Keep the caret inside the field.
        let caretOffset = measure(buffer.caret)
        let textWidth = measure(buffer.text.count)
        if caretOffset - model.scrollX > content.width - 2 { model.scrollX = caretOffset - content.width + 2 }
        if caretOffset - model.scrollX < 0 { model.scrollX = caretOffset }
        model.scrollX = min(max(model.scrollX, 0), max(0, textWidth - content.width + 2))
        let textX = content.minX - model.scrollX

        MUIClip(id: MUIID(id.raw + ".clip"), rect: content) {
            if editing && buffer.hasSelection {
                let start = measure(buffer.selection.lowerBound)
                let end = measure(buffer.selection.upperBound)
                MUIPanel(id: MUIID(id.raw + ".selection"),
                         frame: MUIRect(x: textX + start, y: frame.midY - font.pointSize * 0.7,
                                        width: end - start, height: font.pointSize * 1.4),
                         style: .custom(color: selectionColor, borderWidth: 0, borderColor: .clear),
                         cornerRadius: 2)
            }
            if buffer.text.isEmpty {
                MUIText(id: MUIID(id.raw + ".placeholder"), placeholder, font: font,
                        position: MUIPoint(x: content.minX, y: frame.midY), color: placeholderColor,
                        hAlign: .leading, vAlign: .center)
            } else {
                MUIText(id: MUIID(id.raw + ".text"), buffer.text, font: font,
                        position: MUIPoint(x: textX, y: frame.midY), color: style.foreground,
                        hAlign: .leading, vAlign: .center)
            }
            // Caret: solid for half a second after an edit, then blinks.
            if editing && !buffer.hasSelection {
                let sinceEdit = context.time - model.lastEditTime
                if sinceEdit < 0.5 || Int(sinceEdit * 2) % 2 == 0 {
                    MUIPanel(id: MUIID(id.raw + ".caret"),
                             frame: MUIRect(x: textX + caretOffset, y: frame.midY - font.pointSize * 0.65,
                                            width: 2, height: font.pointSize * 1.3),
                             style: .custom(color: style.focusRingColor, borderWidth: 0, borderColor: .clear),
                             cornerRadius: 1)
                }
            }
        }
        .emit(into: &list, context: context)

        // Keep frames coming while editing so the caret blinks.
        if editing { context.requestRedraw() }
    }
}
