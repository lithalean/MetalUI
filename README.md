# MetalUI

A retained-mode UI kit for Apple platforms, drawn entirely with Metal. You describe your UI declaratively from your own state, much as in SwiftUI. MetalUI lays it out, keeps per-widget animation, focus and scroll state between frames, and draws the whole scene in one render pass.

MetalUI was written for full-screen Metal apps and games whose menus are animated, art-directed and driven by gamepad, touch or mouse. It's also used for complete desktop apps; [NUPTool](https://github.com/lithalean/NUPTool) has no other UI framework.

- **Zero package dependencies.** Apple system frameworks only (Metal, MetalKit, simd, CoreText, CoreGraphics, and AppKit / UIKit / SwiftUI for hosting).
- **One renderer, one pass.** Panels, text, images, indicators and glass materials are SDF and atlas shaders batched into a single draw list.
- **CoreText text** with glyph atlases, multi-line layout, truncation and text fields with editing.
- **Input and focus** for gamepad, keyboard, mouse and touch, with focus navigation.
- **Retained animation**, keyed by stable widget IDs.

## Requirements

| Platform | Minimum |
| --- | --- |
| macOS | 14 |
| iOS / iPadOS | 17 |
| tvOS | 26 |

Swift tools 6.2 (Xcode 26 or later).

## Installation

Add MetalUI with Swift Package Manager:

```swift
dependencies: [
    .package(url: "https://github.com/lithalean/MetalUI.git", branch: "main")
],
targets: [
    .target(name: "MyApp", dependencies: ["MetalUI"])
]
```

Or in Xcode: **File › Add Package Dependencies…** and enter the repository URL.

## Quick start

A scene is rebuilt from your state each frame. Widgets are value types with stable IDs:

```swift
import SwiftUI
import MetalUI

struct ContentView: View {
    @State private var taps = 0

    var body: some View {
        MUIView { context in
            let card = MUIRect(center: MUIPoint(x: context.bounds.midX, y: context.bounds.midY),
                               size: MUISize(width: 320, height: 160))
            let title = MUIRect(x: card.minX, y: card.minY + 20, width: card.width, height: 40)
            let button = MUIRect(x: card.midX - 80, y: card.maxY - 64, width: 160, height: 40)
            return MUIScene {
                MUIPanel(id: "card", frame: card)
                MUIText(id: "title", "Hello, MetalUI",
                        font: .system(pointSize: 22, weight: .semibold), centeredIn: title)
                MUIButton(id: "tap", frame: button, title: "Tapped \(taps)") { taps += 1 }
            }
        }
    }
}
```

## Hosting

| Host | Use it for |
| --- | --- |
| `MUIView` | A MetalUI scene inside a SwiftUI view hierarchy (macOS, iOS, tvOS) |
| `MUIHostView` | An `MTKView` subclass for AppKit or UIKit apps: input, file drops, text input |
| `MUIWindow` | A complete AppKit settings-style window drawn with MetalUI |
| `MUIStatusItem`, `MUIPanelWindow` | Menu bar extras with a MetalUI panel |
| `MUIRenderer` | Your own Metal render loop: encode a scene into your pass |

## Widgets

Containers and layout: `MUIPanel`, `MUIGroup`, `MUILayer`, `MUIClip`, `MUIScrollView`, `MUIGrid`, `MUILayout`

Text: `MUIText`, `MUIMultilineText`, `MUIStackedText`, `MUITextField`

Controls: `MUIButton`, `MUIToggle`, `MUISegmentedControl`, `MUICategoryBar`, `MUISelectionIndicator`, `MUIActionHint`, `MUIActionPrompt`

Data: `MUIValueRow`, `MUIGraph`, `MUIMirroredGraph`, `MUIBarChart`, `MUIMeter`, `MUILevelGauge`, `MUIProgressBar`, `MUIActivityIndicator`

Images: `MUIImage` (files, `CGImage`s or your own loader, downsampled and cached on the GPU; tintable for template icons). Xbox and PlayStation controller glyphs and status icons are built into the shaders for action hints.

Themes are `MUITheme` values (`.game` is the default), so one scene can be restyled per app or per feature.

## Documentation

[Docs/MetalUIDesign.md](Docs/MetalUIDesign.md) is the design and implementation reference: architecture, render core, text, layout, input and focus, animation, the shaders, and each later addition.

## Tests

The tests use Swift Testing. Some render offscreen and need a Metal device. Run them in Xcode, or from Terminal with the full Xcode toolchain selected (SwiftPM compiles the `.metal` shaders only then):

```sh
swift test
```

## Contributing

Issues and pull requests are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md). Please follow the [Code of Conduct](CODE_OF_CONDUCT.md), and report security problems as described in [SECURITY.md](SECURITY.md).

## License

MetalUI is released under the [BSD 3-Clause License](LICENSE).
