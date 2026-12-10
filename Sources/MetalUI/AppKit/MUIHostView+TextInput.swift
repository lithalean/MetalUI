//
//  MUIHostView+TextInput.swift
//  MetalUI
//
//  macOS keyboard → MUITextEditCommand while a text field is editing
//  (MUIFocusEngine.wantsTextInput). Covers typing, caret/selection keys,
//  and the standard ⌘ shortcuts. Input methods (marked text, e.g.
//  Japanese) need NSTextInputClient and are not handled yet.
//

#if os(macOS)
import AppKit

extension MUIHostView {
    /// Handles `event` as text editing. Returns false to fall back to
    /// navigation handling.
    func handleTextKey(_ event: NSEvent) -> Bool {
        guard focus.wantsTextInput else { return false }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let shift = flags.contains(.shift)
        let command = flags.contains(.command)

        if command, let key = event.charactersIgnoringModifiers?.lowercased() {
            switch key {
            case "a": return send(.selectAll)
            case "c": copySelection(); return true
            case "x":
                copySelection()
                return send(.deleteBackward)
            case "v":
                guard let string = NSPasteboard.general.string(forType: .string) else { return true }
                return send(.insert(string))
            default: break
            }
        }

        switch event.specialKey {
        case .leftArrow?: return send(command ? .moveToStart(extend: shift) : .moveLeft(extend: shift))
        case .rightArrow?: return send(command ? .moveToEnd(extend: shift) : .moveRight(extend: shift))
        case .upArrow?, .home?: return send(.moveToStart(extend: shift))
        case .downArrow?, .end?: return send(.moveToEnd(extend: shift))
        case .delete?, .backspace?: return send(.deleteBackward)
        case .deleteForward?: return send(.deleteForward)
        case .carriageReturn?, .enter?, .newline?: return send(.submit)
        case .tab?, .backTab?: return false
        default: break
        }
        if event.charactersIgnoringModifiers == "\u{1b}" { return send(.cancel) }
        if command || flags.contains(.control) { return false }

        guard let characters = event.characters, !characters.isEmpty,
              !characters.unicodeScalars.contains(where: { $0.properties.generalCategory == .control })
        else { return false }
        return send(.insert(characters))
    }

    private func send(_ command: MUITextEditCommand) -> Bool {
        focus.sendText(command)
        needsDisplay = true
        return true
    }

    private func copySelection() {
        guard let text = focus.editingSelectedText, !text.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}
#endif
