//
//  MUIHostView+TextInput+UIKit.swift
//  MetalUI
//
//  iOS text entry. The host view itself must stay a plain responder (it
//  takes presses), so a hidden proxy conforming to UIKeyInput becomes first
//  responder only while a text field is editing — which is what brings up
//  the software keyboard. Hardware-keyboard caret/shortcut keys arrive as
//  key commands on the proxy. tvOS will get its own MetalUI keyboard.
//

#if os(iOS)
import UIKit

final class MUITextInputProxy: UIView, UIKeyInput {
    weak var focus: MUIFocusEngine?
    /// Ask the host for a frame after an edit.
    var onEdit: (() -> Void)?

    // UITextInputTraits: a URL / search field.
    var keyboardType: UIKeyboardType = .webSearch
    var returnKeyType: UIReturnKeyType = .go
    var autocapitalizationType: UITextAutocapitalizationType = .none
    var autocorrectionType: UITextAutocorrectionType = .no
    var spellCheckingType: UITextSpellCheckingType = .no
    var smartQuotesType: UITextSmartQuotesType = .no
    var smartDashesType: UITextSmartDashesType = .no

    override var canBecomeFirstResponder: Bool { true }

    // Always true so Delete keeps arriving; the buffer ignores it when empty.
    var hasText: Bool { true }

    func insertText(_ text: String) {
        send(text == "\n" ? .submit : .insert(text))
    }

    func deleteBackward() {
        send(.deleteBackward)
    }

    override var keyCommands: [UIKeyCommand]? {
        var commands: [UIKeyCommand] = []
        for (input, plain, toEdge) in [
            (UIKeyCommand.inputLeftArrow, #selector(moveLeft), #selector(moveToStart)),
            (UIKeyCommand.inputRightArrow, #selector(moveRight), #selector(moveToEnd)),
        ] {
            commands.append(UIKeyCommand(input: input, modifierFlags: [], action: plain))
            commands.append(UIKeyCommand(input: input, modifierFlags: .shift, action: plain))
            commands.append(UIKeyCommand(input: input, modifierFlags: .command, action: toEdge))
            commands.append(UIKeyCommand(input: input, modifierFlags: [.command, .shift], action: toEdge))
        }
        commands.append(UIKeyCommand(input: UIKeyCommand.inputEscape, modifierFlags: [], action: #selector(cancelEditing)))
        commands.append(UIKeyCommand(input: "a", modifierFlags: .command, action: #selector(selectAll(_:))))
        commands.append(UIKeyCommand(input: "c", modifierFlags: .command, action: #selector(copy(_:))))
        commands.append(UIKeyCommand(input: "x", modifierFlags: .command, action: #selector(cut(_:))))
        commands.append(UIKeyCommand(input: "v", modifierFlags: .command, action: #selector(paste(_:))))
        for command in commands { command.wantsPriorityOverSystemBehavior = true }
        return commands
    }

    @objc private func moveLeft(_ command: UIKeyCommand) {
        send(.moveLeft(extend: command.modifierFlags.contains(.shift)))
    }

    @objc private func moveRight(_ command: UIKeyCommand) {
        send(.moveRight(extend: command.modifierFlags.contains(.shift)))
    }

    @objc private func moveToStart(_ command: UIKeyCommand) {
        send(.moveToStart(extend: command.modifierFlags.contains(.shift)))
    }

    @objc private func moveToEnd(_ command: UIKeyCommand) {
        send(.moveToEnd(extend: command.modifierFlags.contains(.shift)))
    }

    @objc private func cancelEditing() {
        send(.cancel)
    }

    override func selectAll(_ sender: Any?) {
        send(.selectAll)
    }

    override func copy(_ sender: Any?) {
        guard let text = focus?.editingSelectedText, !text.isEmpty else { return }
        UIPasteboard.general.string = text
    }

    override func cut(_ sender: Any?) {
        copy(sender)
        send(.deleteBackward)
    }

    override func paste(_ sender: Any?) {
        guard let string = UIPasteboard.general.string else { return }
        send(.insert(string))
    }

    private func send(_ command: MUITextEditCommand) {
        focus?.sendText(command)
        onEdit?()
    }
}

extension MUIHostView {
    /// Shows or hides the keyboard to match the focus engine's editing state.
    /// Call after delivering input that may have started or ended editing.
    func syncTextInput() {
        let proxy = textInputProxy
        if proxy.superview == nil {
            proxy.isHidden = true
            proxy.focus = focus
            proxy.onEdit = { [weak self] in
                self?.setNeedsDisplay()
                self?.syncTextInput()
            }
            addSubview(proxy)
        }
        if focus.wantsTextInput {
            if !proxy.isFirstResponder { proxy.becomeFirstResponder() }
        } else if proxy.isFirstResponder {
            proxy.resignFirstResponder()
            becomeFirstResponder()
        }
    }
}
#endif
