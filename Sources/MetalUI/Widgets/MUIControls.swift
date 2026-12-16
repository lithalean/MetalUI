//
//  MUIControls.swift
//  MetalUI
//
//  Pointer-and-keyboard controls for desktop/app hosts: button, toggle
//  switch, progress bar, and activity indicator. Each registers itself with
//  the focus engine (with its own action), reads hover/press/focus state
//  back from it, and eases its visual state through the retained store —
//  same model as the menu widgets, aimed at a mouse instead of a gamepad.
//

import Foundation

extension MUIColor {
    /// Linear blend toward `other` (`amount` 0 → self, 1 → other).
    public func mixed(with other: MUIColor, amount: Float) -> MUIColor {
        let t = min(max(amount, 0), 1)
        return MUIColor(r: r + (other.r - r) * t, g: g + (other.g - g) * t,
                        b: b + (other.b - b) * t, a: a + (other.a - a) * t)
    }
}

// MARK: - Style

/// Colors and shape for MUIButton. Defaults suit dark chrome; hosts make
/// their own variants (prominent, sidebar row, icon button, …).
nonisolated public struct MUIControlStyle: Sendable {
    public var background: MUIColor
    public var hoverBackground: MUIColor
    public var pressedBackground: MUIColor
    public var selectedBackground: MUIColor
    public var foreground: MUIColor
    public var selectedForeground: MUIColor
    public var disabledForeground: MUIColor
    public var borderColor: MUIColor
    public var borderWidth: Float
    public var cornerRadius: Float
    public var font: MUIFont
    public var focusRingColor: MUIColor
    /// Leading/trailing content padding.
    public var padding: Float

    public init(background: MUIColor = .clear,
                hoverBackground: MUIColor = MUIColor(r: 1, g: 1, b: 1, a: 0.08),
                pressedBackground: MUIColor = MUIColor(r: 1, g: 1, b: 1, a: 0.16),
                selectedBackground: MUIColor = MUIColor(r: 1, g: 1, b: 1, a: 0.12),
                foreground: MUIColor = MUIColor(r: 0.95, g: 0.95, b: 0.95),
                selectedForeground: MUIColor? = nil,
                disabledForeground: MUIColor = MUIColor(r: 0.95, g: 0.95, b: 0.95, a: 0.3),
                borderColor: MUIColor = .clear,
                borderWidth: Float = 0,
                cornerRadius: Float = 6,
                font: MUIFont = .system(pointSize: 13, weight: .regular),
                focusRingColor: MUIColor = MUIColor(r: 0.25, g: 0.55, b: 1, a: 0.9),
                padding: Float = 10) {
        self.background = background
        self.hoverBackground = hoverBackground
        self.pressedBackground = pressedBackground
        self.selectedBackground = selectedBackground
        self.foreground = foreground
        self.selectedForeground = selectedForeground ?? foreground
        self.disabledForeground = disabledForeground
        self.borderColor = borderColor
        self.borderWidth = borderWidth
        self.cornerRadius = cornerRadius
        self.font = font
        self.focusRingColor = focusRingColor
        self.padding = padding
    }
}

// MARK: - Button

/// A clickable region with an optional icon and title. With neither, it's
/// a hover/press/selection background plus hit area that the host draws
/// row content over (sidebar rows, list rows).
public struct MUIButton: MUIWidget {
    public let id: MUIID
    public var frame: MUIRect
    public var title: String?
    /// Template image tinted with the foreground color.
    public var icon: MUIImageSource?
    public var iconSize: Float
    public var style: MUIControlStyle
    public var alignment: MUIHorizontalAlignment
    public var isEnabled: Bool
    public var isSelected: Bool
    public var action: (() -> Void)?

    public init(id: MUIID, frame: MUIRect, title: String? = nil, icon: MUIImageSource? = nil,
                iconSize: Float = 16, style: MUIControlStyle = MUIControlStyle(),
                alignment: MUIHorizontalAlignment = .center,
                isEnabled: Bool = true, isSelected: Bool = false,
                action: (() -> Void)? = nil) {
        self.id = id
        self.frame = frame
        self.title = title
        self.icon = icon
        self.iconSize = iconSize
        self.style = style
        self.alignment = alignment
        self.isEnabled = isEnabled
        self.isSelected = isSelected
        self.action = action
    }

    /// Width that fits the icon + title with the style's padding.
    public static func fittingWidth(title: String?, hasIcon: Bool, iconSize: Float = 16,
                                    style: MUIControlStyle, context: MUIContext) -> Float {
        var width = style.padding * 2
        if hasIcon { width += iconSize }
        if let title, !title.isEmpty {
            if hasIcon { width += 6 }
            width += context.measureText(title, style.font)
        }
        return width
    }

    public func emit(into list: inout MUIDrawList, context: MUIContext) {
        let focus = context.focus
        if isEnabled {
            if let action {
                focus.register(id: id, frame: frame, onActivate: action)
            } else {
                focus.register(id: id, frame: frame)
            }
        }
        let hovered = isEnabled && focus.isHovered(id)
        let hover = context.animate(id, "hover", to: hovered ? 1 : 0, curve: .easeOut(duration: 0.12))

        var background = style.background.mixed(with: style.hoverBackground, amount: hover)
        if isSelected { background = style.selectedBackground }
        if isEnabled && focus.isPressed(id) { background = style.pressedBackground }

        if background.a > 0.001 || style.borderWidth > 0 {
            list.addPanel(MUIPanelCmd(rect: frame, cornerRadius: style.cornerRadius, color: background,
                                      borderWidth: style.borderWidth, borderColor: style.borderColor))
        }
        if isEnabled && focus.focusVisible && focus.isFocused(id) {
            list.addPanel(MUIPanelCmd(rect: frame.insetBy(dx: -2, dy: -2), cornerRadius: style.cornerRadius + 2,
                                      color: .clear, borderWidth: 2, borderColor: style.focusRingColor))
        }

        // Content: [icon][6][title], placed by alignment.
        let foreground = !isEnabled ? style.disabledForeground
            : isSelected ? style.selectedForeground : style.foreground
        let hasTitle = !(title ?? "").isEmpty
        guard icon != nil || hasTitle else { return }
        let available = frame.width - style.padding * 2
        let iconWidth: Float = icon == nil ? 0 : iconSize
        let gap: Float = icon != nil && hasTitle ? 6 : 0
        let titleMax = max(0, available - iconWidth - gap)
        let titleWidth = hasTitle ? min(context.measureText(title ?? "", style.font), titleMax) : 0
        let contentWidth = iconWidth + gap + titleWidth

        var x: Float
        switch alignment {
        case .leading: x = frame.minX + style.padding
        case .center: x = frame.midX - contentWidth * 0.5
        case .trailing: x = frame.maxX - style.padding - contentWidth
        }
        if let icon {
            let iconRect = MUIRect(x: x, y: frame.midY - iconSize * 0.5, width: iconSize, height: iconSize)
            list.addImage(MUIImageCmd(rect: iconRect, source: icon, contentMode: .fit, tint: foreground))
            x += iconSize + gap
        }
        if let title, hasTitle {
            MUIText(id: MUIID(id.raw + ".title"), title, font: style.font,
                    in: MUIRect(x: x, y: frame.minY, width: titleMax, height: frame.height),
                    color: foreground)
                .emit(into: &list, context: context)
        }
    }
}

// MARK: - Toggle

/// An on/off switch. `frame` is the switch itself (about 2:1).
public struct MUIToggle: MUIWidget {
    public let id: MUIID
    public var frame: MUIRect
    public var isOn: Bool
    public var isEnabled: Bool
    public var onColor: MUIColor
    public var offColor: MUIColor
    public var knobColor: MUIColor
    public var action: () -> Void

    public init(id: MUIID, frame: MUIRect, isOn: Bool, isEnabled: Bool = true,
                onColor: MUIColor = MUIColor(r: 0.2, g: 0.78, b: 0.35),
                offColor: MUIColor = MUIColor(r: 1, g: 1, b: 1, a: 0.18),
                knobColor: MUIColor = .white,
                action: @escaping () -> Void) {
        self.id = id
        self.frame = frame
        self.isOn = isOn
        self.isEnabled = isEnabled
        self.onColor = onColor
        self.offColor = offColor
        self.knobColor = knobColor
        self.action = action
    }

    public func emit(into list: inout MUIDrawList, context: MUIContext) {
        if isEnabled { context.focus.register(id: id, frame: frame, onActivate: action) }
        let position = context.animate(id, "on", to: isOn ? 1 : 0,
                                       curve: .spring(response: 0.25, damping: 0.85))
        let alpha: Float = isEnabled ? 1 : 0.4
        let radius = frame.height * 0.5
        list.addPanel(MUIPanelCmd(rect: frame, cornerRadius: radius,
                                  color: offColor.mixed(with: onColor, amount: position).opacity(alpha)))
        let inset: Float = 2
        let knob = frame.height - inset * 2
        let travel = frame.width - inset * 2 - knob
        let knobRect = MUIRect(x: frame.minX + inset + travel * position, y: frame.minY + inset,
                               width: knob, height: knob)
        list.addPanel(MUIPanelCmd(rect: knobRect, cornerRadius: knob * 0.5, color: knobColor.opacity(alpha)))
        if isEnabled && context.focus.focusVisible && context.focus.isFocused(id) {
            list.addPanel(MUIPanelCmd(rect: frame.insetBy(dx: -2, dy: -2), cornerRadius: radius + 2,
                                      color: .clear, borderWidth: 2,
                                      borderColor: MUIColor(r: 0.25, g: 0.55, b: 1, a: 0.9)))
        }
    }
}

// MARK: - Segmented control

/// A row of mutually exclusive choices: a rounded track with a pill that
/// glides to the selected segment. Each segment is its own focus target
/// (click, or arrow to it and press Return/Space).
public struct MUISegmentedControl: MUIWidget {
    public let id: MUIID
    public var frame: MUIRect
    public var segments: [String]
    public var selectedIndex: Int
    public var isEnabled: Bool
    public var font: MUIFont
    public var trackColor: MUIColor
    public var selectionColor: MUIColor
    public var foreground: MUIColor
    public var selectedForeground: MUIColor
    /// Called with the chosen index (also when it's already selected).
    public var action: (Int) -> Void

    public init(id: MUIID, frame: MUIRect, segments: [String], selectedIndex: Int, isEnabled: Bool = true,
                font: MUIFont = .system(pointSize: 12, weight: .medium),
                trackColor: MUIColor = MUIColor(r: 1, g: 1, b: 1, a: 0.08),
                selectionColor: MUIColor = MUIColor(r: 1, g: 1, b: 1, a: 0.22),
                foreground: MUIColor = MUIColor(r: 1, g: 1, b: 1, a: 0.7),
                selectedForeground: MUIColor = MUIColor(r: 1, g: 1, b: 1, a: 0.95),
                action: @escaping (Int) -> Void) {
        self.id = id
        self.frame = frame
        self.segments = segments
        self.selectedIndex = selectedIndex
        self.isEnabled = isEnabled
        self.font = font
        self.trackColor = trackColor
        self.selectionColor = selectionColor
        self.foreground = foreground
        self.selectedForeground = selectedForeground
        self.action = action
    }

    /// The rect of segment `index` (equal widths across the frame).
    public func segmentFrame(_ index: Int) -> MUIRect {
        let width = frame.width / Float(max(segments.count, 1))
        return MUIRect(x: frame.minX + Float(index) * width, y: frame.minY, width: width, height: frame.height)
    }

    public func segmentID(_ index: Int) -> MUIID {
        MUIID("\(id.raw).\(index)")
    }

    public func emit(into list: inout MUIDrawList, context: MUIContext) {
        guard !segments.isEmpty else { return }
        let alpha: Float = isEnabled ? 1 : 0.4
        let radius = min(6, frame.height / 2)
        list.addPanel(MUIPanelCmd(rect: frame, cornerRadius: radius, color: trackColor.opacity(alpha)))

        // The pill glides between segments.
        let selected = min(max(selectedIndex, 0), segments.count - 1)
        let position = context.animate(id, "selection", to: Float(selected),
                                       curve: .spring(response: 0.25, damping: 0.9))
        let width = frame.width / Float(segments.count)
        let inset: Float = 2
        let pill = MUIRect(x: frame.minX + position * width + inset, y: frame.minY + inset,
                           width: width - inset * 2, height: frame.height - inset * 2)
        list.addPanel(MUIPanelCmd(rect: pill, cornerRadius: max(radius - inset, 0),
                                  color: selectionColor.opacity(alpha)))

        let focus = context.focus
        for (index, title) in segments.enumerated() {
            let segment = segmentFrame(index)
            let segmentID = segmentID(index)
            if isEnabled {
                focus.register(id: segmentID, frame: segment) { action(index) }
                if index != selected, focus.isHovered(segmentID) {
                    list.addPanel(MUIPanelCmd(rect: segment.insetBy(dx: inset, dy: inset),
                                              cornerRadius: max(radius - inset, 0),
                                              color: MUIColor(r: 1, g: 1, b: 1, a: 0.06)))
                }
                if focus.focusVisible && focus.isFocused(segmentID) {
                    list.addPanel(MUIPanelCmd(rect: segment.insetBy(dx: 1, dy: 1), cornerRadius: radius,
                                              color: .clear, borderWidth: 2,
                                              borderColor: MUIColor(r: 0.25, g: 0.55, b: 1, a: 0.9)))
                }
            }
            let color = index == selected ? selectedForeground : foreground
            MUIText(id: MUIID("\(segmentID.raw).title"), title, font: font,
                    in: segment.insetBy(dx: 6, dy: 0), color: color.opacity(alpha), alignment: .center)
                .emit(into: &list, context: context)
        }
    }
}

// MARK: - Progress

/// A horizontal progress bar. `value` nil = indeterminate (a sliding
/// segment; keeps the host redrawing while shown).
public struct MUIProgressBar: MUIWidget {
    public let id: MUIID
    public var frame: MUIRect
    public var value: Float?
    public var trackColor: MUIColor
    public var fillColor: MUIColor

    public init(id: MUIID, frame: MUIRect, value: Float?,
                trackColor: MUIColor = MUIColor(r: 1, g: 1, b: 1, a: 0.12),
                fillColor: MUIColor = MUIColor(r: 0.25, g: 0.55, b: 1)) {
        self.id = id
        self.frame = frame
        self.value = value
        self.trackColor = trackColor
        self.fillColor = fillColor
    }

    public func emit(into list: inout MUIDrawList, context: MUIContext) {
        let radius = frame.height * 0.5
        list.addPanel(MUIPanelCmd(rect: frame, cornerRadius: radius, color: trackColor))
        if let value {
            let shown = context.animate(id, "value", to: min(max(value, 0), 1),
                                        curve: .easeOut(duration: 0.2))
            let width = frame.width * shown
            guard width > 0.5 else { return }
            list.addPanel(MUIPanelCmd(rect: MUIRect(x: frame.minX, y: frame.minY,
                                                    width: max(width, frame.height), height: frame.height),
                                      cornerRadius: radius, color: fillColor))
        } else {
            let period = 1.2
            let phase = Float(context.time.truncatingRemainder(dividingBy: period) / period)
            let segment = frame.width * 0.3
            let x = frame.minX - segment + (frame.width + segment) * phase
            list.pushClip(frame)
            list.addPanel(MUIPanelCmd(rect: MUIRect(x: x, y: frame.minY, width: segment, height: frame.height),
                                      cornerRadius: radius, color: fillColor))
            list.popClip()
            context.requestRedraw()
        }
    }
}

/// A small spinning-dots activity indicator (keeps the host redrawing
/// while shown).
public struct MUIActivityIndicator: MUIWidget {
    public let id: MUIID
    public var frame: MUIRect
    public var color: MUIColor

    public init(id: MUIID, frame: MUIRect, color: MUIColor = MUIColor(r: 1, g: 1, b: 1, a: 0.8)) {
        self.id = id
        self.frame = frame
        self.color = color
    }

    public func emit(into list: inout MUIDrawList, context: MUIContext) {
        let dots = 8
        let size = min(frame.width, frame.height)
        let dot = size * 0.2
        let radius = (size - dot) * 0.5
        let lead = Float((context.time * 1.25).truncatingRemainder(dividingBy: 1)) * Float(dots)
        for index in 0..<dots {
            let angle = Float(index) / Float(dots) * 2 * .pi - .pi / 2
            let center = MUIPoint(x: frame.midX + cos(angle) * radius, y: frame.midY + sin(angle) * radius)
            // Brightest at the lead dot, fading behind it.
            var behind = lead - Float(index)
            if behind < 0 { behind += Float(dots) }
            let alpha = 0.25 + 0.75 * (1 - behind / Float(dots))
            list.addPanel(MUIPanelCmd(rect: MUIRect(center: center, size: MUISize(width: dot, height: dot)),
                                      cornerRadius: dot * 0.5, color: color.opacity(alpha)))
        }
        context.requestRedraw()
    }
}
