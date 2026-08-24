//
//  MUIInput.swift
//  MetalUI
//
//  The abstract input vocabulary (design doc §11). MetalUI never owns
//  input devices — the host translates its own controller/touch/keyboard
//  events into MUIInputEvents and injects them. In GameName the adapter
//  lives game-side: ControllerModel delegate calls → MUIInputEvent.
//
//  Mapping from the game's delegate vocabulary (ControllerDelegates.swift):
//    navigateUp/Down/Left/Right          → .move(direction)
//    selectMenuItem / selectOption       → .confirm
//    goBack                              → .cancel
//    closeMenu / closeBuild              → .tertiary (host decides)
//    previous/nextMainCategory (bumpers) → .categoryPrevious / .categoryNext
//    touch taps                          → .pointerDown / .pointerUp
//

nonisolated public enum MUIDirection: Hashable, Sendable {
    case up, down, left, right
}

nonisolated public enum MUIInputEvent: Sendable {
    /// D-pad / stick / arrow-key spatial navigation.
    case move(MUIDirection)
    /// A — activate the focused widget.
    case confirm
    /// B — back out.
    case cancel
    /// X — context action (host-defined).
    case secondary
    /// Y — context action (host-defined).
    case tertiary
    /// Shoulder buttons — main category paging (host-defined; the focus
    /// engine forwards these to `onUnhandled`).
    case categoryNext
    case categoryPrevious
    /// Touch/mouse in the same top-left layout space as everything else.
    case pointerMoved(MUIPoint)
    case pointerDown(MUIPoint)
    case pointerUp(MUIPoint)
    case scroll(Float)
}

/// The receiving end of injected input. MUIFocusEngine conforms; hosts hold
/// `any MUIInputHost` and forward their translated events into it.
@MainActor
public protocol MUIInputHost: AnyObject {
    func send(_ event: MUIInputEvent)
}
