//
//  MetalUIDesign.md
//  MetalUI
//
//  Design + implementation-ground for MetalUI: a standalone, zero-dependency,
//  retained-mode UI kit for full-screen Metal applications.
//  Authored: August 23, 2026 (design phase — no code exists yet)
//  Handoff: groundwork spec for implementation (Fable).
//
//  Use with: GameName/MasterIndex.md and MercuryEngine/Docs/EngineIndex.md
//  for the surrounding project context.
//

# MetalUI — Design & Implementation Ground

> **Status**: Design approved, pre-implementation.
> **Package**: `MetalUI` (new sibling of `MercuryEngine`, `GameName`, and the feature packages)
> **Rule**: **zero package dependencies** — Apple system frameworks only.

---

## 1. Purpose

Three feature packages — `MenuFeature`, `ActionFeature` (Build), `CreationFeature`
(Character Creation) — each hand-roll the *same* Metal-drawn menu chrome. An
audit found **90–98% duplication** across their window panels, sub-windows,
category bars, selection indicators, and action hints, plus parallel copies of
every shader (`menu_*`, `build_*`, `creation_*` variants that differ only in
function name). A design change today must be made in three or four places.

`MetalUI` is the single home for that shared, GPU-rendered menu UI: **write the
chrome once, theme it per feature, change it in one place.**

### Why a standalone kit (not "more UI in MercuryEngine")

The menu look-and-feel is an *application's* art direction, not engine runtime
infrastructure. Keeping it out of the engine preserves the engine's portability
and mirrors the proven feature-package architecture. `MetalUI` is reusable
across *any* full-screen Metal app (this game today; other Mercury-based Metal
apps later), which it can only be if it depends on nothing game-specific.

### Non-goals (explicitly out of scope)

| Not this | Because |
|----------|---------|
| An immediate-mode (Dear ImGui) framework | ImGui was inspiration for the *ergonomics* only. Our consumers are animated, art-directed, gamepad+touch menus — retained mode's home turf. We do this the Apple way. |
| Absorbing the engine's in-world HUD/prompts | `InteractionPrompt`, `CombatPrompt`, `HUDButton`, `MiniMap` stay in MercuryEngine. Moving them here would force `MercuryEngine → MetalUI`, breaking the engine's zero-dep rule. See §13. |
| Replacing SwiftUI | The editor (MercuryEditor) is and stays a SwiftUI shell. MetalUI is for full-screen Metal apps, not general app UI. |
| Feature-specific *content* | Inventory rows, quest log, skill cards, class wheel, race options, icon sets, and per-screen state stay in their feature packages (§12). |

---

## 2. Core principles

1. **Zero package dependencies.** Same rule as MercuryEngine. Allowed Apple
   frameworks: `Metal`, `MetalKit`, `simd`, `CoreText`, `CoreGraphics`,
   `SwiftUI`, `GameController` (see §11 caveat), `UIKit`/`AppKit` (platform
   bridge only). No `MercuryEngine`, no third-party.
2. **Retained mode, declarative authoring.** Features *describe* their UI from
   state (SwiftUI-like); MetalUI *retains* per-widget visual state (animation
   phase, focus, scroll) across frames so polish survives. This is retained
   semantics with declarative ergonomics — not per-frame throwaway (§8).
3. **One view, one draw list, one present.** A whole menu is a single `MTKView`
   driven by one coordinator that batches every widget into one command buffer
   and presents one drawable. This replaces today's stack of per-widget
   `MTKViewDelegate`s (see the anti-pattern in
   `MenuFeature/.../MenuWindowRenderer.swift`).
4. **The Apple way.** Idiomatic Swift API (`@Observable`, value-type
   descriptions, `MTKViewDelegate`, `UIViewRepresentable`/`NSViewRepresentable`
   bridge), CoreText for glyphs, no bespoke re-implementations of what the SDK
   provides.
5. **Input is injected, never owned.** MetalUI defines an abstract focus/pointer
   vocabulary; the host translates its own controller/touch into it (§11). Keeps
   the kit portable and dependency-clean.
6. **Match existing build conventions.** Package settings, shader-library
   loading, and `Bundle.module` metallib mirror MercuryEngine exactly (§4, §6).

---

## 3. Architecture at a glance

```
Host app / feature package
    │  builds a declarative description from its own @Observable state
    ▼
MUIView  (SwiftUI: UIViewRepresentable / NSViewRepresentable wrapping MTKView)
    │
    ▼
MUIRenderer  (the ONE MTKViewDelegate — owns device, queue, atlas, pipelines)
    │  1. evaluate description → layout  2. reconcile w/ retained state store
    │  3. widgets emit into a single MUIDrawList  4. one encoder, one present
    ▼
Draw core:  MUIDrawList → MUIShaderLibrary pipelines → drawable
Text core:  MUIFontAtlas (CoreText-baked) → glyph quads in the same draw list
Input core: MUIFocusEngine consumes injected MUIInputEvent → updates focus
```

**Layer boundaries inside the package:**

- `Core/` — no Metal, no SwiftUI: geometry, layout, theme, focus, draw-list
  *description* types (pure, testable, `Sendable` value types).
- `Render/` — Metal: renderer, pipelines, atlas, buffers, shader library.
- `Widgets/` — the widget set (panel, bar, text, list, grid, indicator, hint).
- `SwiftUI/` — the `MUIView` bridge.
- `Shaders/` — `.metal` + `.h`, compiled into `Bundle.module`.

`Core/` never imports `Render/`. This mirrors MercuryEngine's Core/Rendering
split and keeps layout/focus unit-testable without a GPU.

---

## 4. Package layout

```
MetalUI/                                  # sibling of MercuryEngine
├── Package.swift                         # zero deps; mirrors MenuFeature's settings
├── Docs/
│   └── MetalUIDesign.md                  # this document
├── Sources/MetalUI/
│   ├── Core/
│   │   ├── MUIGeometry.swift             # MUIRect, MUIEdgeInsets, anchors
│   │   ├── MUILayout.swift               # layout cursor/stack + resolver
│   │   ├── MUIMenuMetrics.swift          # generalized MenuLayoutMetrics (§9)
│   │   ├── MUITheme.swift                # colors, radii, fonts, spacing (§10)
│   │   ├── MUIFocus.swift                # MUIFocusEngine, MUIFocusEvent, id model
│   │   ├── MUIInput.swift                # MUIInputEvent vocabulary (§11)
│   │   ├── MUIAnimation.swift            # spring/ease + retained anim state (§12)
│   │   └── MUIDrawList.swift             # command accumulation (CPU side)
│   ├── Render/
│   │   ├── MUIRenderer.swift             # the single MTKViewDelegate
│   │   ├── MUIShaderLibrary.swift        # Bundle.module metallib loader (§6)
│   │   ├── MUIPipelineCache.swift        # pipeline states by kind
│   │   ├── MUIFontAtlas.swift            # CoreText → MTLTexture SDF/coverage atlas
│   │   └── MUIBufferPool.swift           # triple-buffered dynamic vertex/uniform
│   ├── Widgets/
│   │   ├── MUIPanel.swift                # rounded-rect panel + bars
│   │   ├── MUIText.swift                 # atlas text run
│   │   ├── MUICategoryBar.swift          # category display (tabs) + selection
│   │   ├── MUISelectionIndicator.swift   # highlight/cursor
│   │   ├── MUIList.swift                 # scrollable rows (row content injected)
│   │   ├── MUIGrid.swift                 # slot grid (cell content injected)
│   │   └── MUIActionHint.swift           # A/X/Y/B button prompts
│   ├── SwiftUI/
│   │   └── MUIView.swift                 # UI/NSViewRepresentable → MTKView
│   ├── Shaders/
│   │   ├── MUICommon.h                   # shared uniform structs (Swift ↔ MSL)
│   │   ├── MUIPanel.metal                # SDF rounded rect (border optional)
│   │   ├── MUIText.metal                 # font-atlas text
│   │   └── MUIIndicator.metal            # selection SDF
│   └── MetalUI.swift                     # umbrella: public entry, MUIScene
└── Tests/MetalUITests/                   # Core is unit-testable w/o GPU
```

### Package.swift (target shape — mirror MenuFeature, drop the dependency)

```swift
// swift-tools-version: 6.2
import PackageDescription

let sharedSwiftSettings: [SwiftSetting] = [
    .defaultIsolation(MainActor.self),
    .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
    .enableUpcomingFeature("InferIsolatedConformances"),
    .enableUpcomingFeature("InferSendableFromCaptures"),
    .enableUpcomingFeature("GlobalActorIsolatedTypesUsability"),
    .enableUpcomingFeature("DisableOutwardActorIsolation"),
    .enableUpcomingFeature("MemberImportVisibility"),
]

let package = Package(
    name: "MetalUI",
    platforms: [.macOS(.v14), .iOS(.v17), .tvOS(.v17)],
    products: [.library(name: "MetalUI", targets: ["MetalUI"])],
    dependencies: [],                              // ← the whole point
    targets: [
        .target(
            name: "MetalUI",
            resources: [.process("Shaders"), .process("Resources")],
            swiftSettings: sharedSwiftSettings
        ),
        .testTarget(name: "MetalUITests", dependencies: ["MetalUI"]),
    ],
    swiftLanguageModes: [.v5]
)
```

---

## 5. Naming convention

Public API uses the **`MUI` prefix** (`MUIRenderer`, `MUIPanel`, `MUIText`,
`MUITheme`, `MUIFocusEvent`, …). Rationale: a feature importing both `MetalUI`
and `MercuryEngine` must not collide, and bare names like `List`/`Text` clash
with SwiftUI. Internal types may drop the prefix. This is decided — do not use
bare generic names for public types.

---

## 6. Render core

### The single renderer

`MUIRenderer: NSObject, MTKViewDelegate` owns the `MTLDevice`, one
`MTLCommandQueue`, the `MUIPipelineCache`, the `MUIFontAtlas`, and the
`MUIBufferPool`. Per frame it:

1. Asks the host (via a closure/protocol) for the current declarative
   description (`MUIScene`), plus `viewportSize` and `menuMode`.
2. Resolves layout (`Core/MUILayout` + `MUIMenuMetrics`).
3. Reconciles against the retained state store (animation/focus/scroll keyed by
   stable widget id).
4. Walks widgets; each appends primitives (panels, text runs, indicators) to a
   single `MUIDrawList`.
5. Encodes the whole draw list into **one** render command encoder, sorted by
   pipeline to minimize state switches, and presents **one** drawable.

This is the explicit fix for the current design where each renderer
(`MenuWindowRenderer`, `MenuCategoryDisplayRenderer`, …) is its own
`MTKViewDelegate` with its own `commandQueue` and its own
`commandBuffer.present(drawable)` — a stack of layered MTKViews re-deriving
layout independently.

### Draw list

`MUIDrawList` accumulates typed commands on the CPU:

```swift
enum MUIPrimitive {
    case panel(MUIPanelCmd)          // rect, radius, color, optional border
    case text(MUITextCmd)            // glyph run: atlas rect list + color
    case indicator(MUIIndicatorCmd)  // rect, radius, color, optional confirmed
    case clip(MUIRect?)              // push/pop scissor for lists/grids
}
```

The renderer batches by primitive kind into shared dynamic buffers from
`MUIBufferPool` (triple-buffered, `storageModeShared`), so one draw call per
kind per clip region rather than one draw call per widget.

### Shader library (mirror MercuryShaderLibrary exactly)

```swift
public enum MUIShaderLibrary {
    public static func make(_ device: MTLDevice) -> MTLLibrary? {
        #if SWIFT_PACKAGE
        return try? device.makeDefaultLibrary(bundle: .module)
        #else
        return device.makeDefaultLibrary()
        #endif
    }
}
```

`.metal` sources in `Sources/MetalUI/Shaders/` compile into `default.metallib`
inside `Bundle.module` automatically (same as the feature packages). Uniform
structs are declared **once** in `MUICommon.h` and shared by Swift and MSL to
avoid the hand-kept `struct ... Uniforms { ... }` duplication seen today.

### Coordinate convention

Pick and document **one** convention in `MUIGeometry` and use it everywhere:
origin **top-left, +Y down, points (not pixels)**; the renderer converts to
Metal NDC in the vertex shader using `viewportSize` (drawable size). This
retires the current per-renderer "flip internally / symmetric around center"
convention that `MenuLayoutMetrics` comments call fragile. Hit-testing (§11)
uses the same top-left point space.

---

## 7. Text rendering (CoreText)

`MUIFontAtlas` bakes glyphs with **CoreText** (`CTFont`, `CTFontCreatePathForGlyph`
for SDF or `CTFontDrawGlyphs` into a `CGContext` for coverage) into an
`MTLTexture`, keyed by (font, size bucket). The host supplies font **data**
(`.otf`), keeping MetalUI font-agnostic and dependency-free:

```swift
public struct MUIFont: Hashable {
    public init(data: Data, pointSize: CGFloat)   // from Bundle.module of the feature
    // or:
    public init(name: String, pointSize: CGFloat) // system font
}
```

Prefer an **SDF atlas** so text stays crisp under the gamepad-mode scale
(`MUIMenuMetrics.scale`); coverage atlas is an acceptable v1 if SDF baking is
deferred — note the tradeoff in code. Glyph runs are shaped simply
(left-to-right, kerning from CoreText advances); complex script shaping is out
of scope.

---

## 8. Widget & authoring model

**Declarative description, retained state.** A feature builds a value-type
`MUIScene` tree each update from its own `@Observable` state; MetalUI keeps a
persistent store keyed by stable `MUIID` for anything that must survive across
frames (animation phase, focus, scroll offset). Same mental model as SwiftUI.

```swift
// Feature side — reads MenuState, produces a description. No renderers, no shaders.
func body(_ s: MenuState) -> MUIScene {
    MUIScene(mode: s.menuMode) {
        MUICategoryBar(id: "top", items: s.categories, selected: s.category)
        MUIPanel(id: "main", style: .panel) {
            MUIList(id: "inventory", rows: s.items) { item in
                MUIRow { MUIText(item.name); MUIText(item.qty, align: .trailing) }
            }
        }
        MUIActionHint(id: "hints", prompts: s.contextPrompts)
    }
}
```

Key points for the implementer:

- Widgets are **value types** describing intent; they do **not** own GPU state.
- Identity is explicit via `id:`. The retained store uses it to carry animation
  and focus. Stable ids are required for correct animation — document this.
- **Content is injected** via builder closures (`MUIList` renders rows the
  feature supplies; `MUIGrid` renders cells the feature supplies). MetalUI owns
  the *frame, scroll, selection, and layout*; the feature owns *what's in a row*.
  This is the seam that keeps inventory/skill/quest content in the features.
- No per-frame allocation in the hot path: reuse buffers, diff cheaply by id.

---

## 9. Layout system

Port `MercuryEngine/.../MenuLayoutMetrics.swift` into `Core/MUIMenuMetrics.swift`
**verbatim in behavior**, with two changes:

1. Drop the `MercuryEngine` import; `MenuMode` moves into MetalUI as
   `MUIMenuMode { case touch, gamepad }`.
2. The HUD-anchor constants (`hudVitalsWidth`, `hudMiniMapWidth`, …) are
   **injected** by the host, not hardcoded, because they encode the *game's* HUD
   geometry — not something a generic kit should know:

```swift
public struct MUIHUDAnchors {           // host supplies; nil = un-flanked / full-screen
    public var vitalsLeftMargin, vitalsWidth: Float
    public var miniMapWidth, miniMapRightMargin: Float
    public var containerHeight, edgePadding, sideMargin, flankGap: Float
}
MUIMenuMetrics.compute(viewportSize:, mode:, anchors: MUIHUDAnchors?)
```

The base design constants (1150×832 panel, 1150×80 bars, sub-window 480×620,
radii, offsets) live in `MUITheme`/`MUIMenuMetrics` defaults and are themeable.
Preserve the touch (fixed, centered) vs gamepad (HUD-docked, anchored width,
clamped uniform scale) math exactly — it is subtle and already correct.

Also add a small general layout layer (`MUILayout`: VStack/HStack/insets/spacer
cursor) for *within-panel* arrangement so widgets don't hardcode offsets like
the current renderers do.

---

## 10. Theming

`MUITheme` centralizes every visual constant currently copy-pasted across the
three features (background `#222222`/`(0.133,0.133,0.133,1)`, corner radii,
border widths, ivory selection color, fonts, gaps, the base metrics). A feature
may pass a theme override; default theme reproduces today's look **pixel-for-
pixel** so migration is invisible. No magic numbers inside widgets.

---

## 11. Input & focus

MetalUI does **not** import `GameController` for ownership; it defines an
abstract vocabulary the host feeds:

```swift
public enum MUIInputEvent {
    case move(MUIDirection)          // up/down/left/right — gamepad dpad/stick or key
    case confirm, cancel             // A / B
    case secondary, tertiary         // X / Y
    case pointerMoved(MUIPoint)      // touch/mouse in top-left point space
    case pointerDown(MUIPoint), pointerUp(MUIPoint)
    case scroll(Float)
}
public protocol MUIInputHost: AnyObject {   // host adopts, forwards events
    func send(_ event: MUIInputEvent)
}
```

`MUIFocusEngine` maintains the focused `MUIID`, resolves `.move` against the
laid-out focusable rects (spatial nav), and reports activations back to the host
via a callback (`onActivate(MUIID)`), or the host reads focus from the retained
store. Touch hit-testing uses the same top-left point space as layout.

**The game's bridge**: `ChunkCoordinator`/feature input already routes through
`ControllerModel` + `UIEventBus.currentInputMode` (see MasterIndex "Input
System"). The game adds a thin adapter: controller/touch → `MUIInputEvent`. That
adapter lives **in the game/feature**, not in MetalUI.

> Caveat to record: `GameController` is a system framework and *may* be used
> directly for a standalone non-game MetalUI app later, but for this project the
> host owns input and injects it. Keep `GameController` out of the `MetalUI`
> target for now.

---

## 12. Animation

Retained per-id state carries animation phase; `MUIAnimation` provides spring
and easing curves driven by the renderer's frame delta. This is how the polish
survives the move: BotW pill pop-ins, slot-anchored selection growth, fades on
input-mode change are expressed as target values on retained widgets, not as
imperative code in a renderer. v1 curves: `spring(response:damping:)` and
`easeOut`. The selection indicator's "confirmed" green-tint state
(CreationFeature-only today) becomes a themeable indicator variant.

---

## 13. What stays out, and the accepted duplication

Because **both** `MercuryEngine` and `MetalUI` are zero-dependency, they cannot
share a common SDF-window base — neither may import the other. Consequence,
accepted deliberately:

- The engine's **in-world** UI (`InteractionPrompt`, `CombatPrompt`,
  `HUDButton`, `MiniMap`, `WindowShader`) stays in MercuryEngine, unchanged.
- MetalUI reimplements its own panel/text/indicator primitives for **menus**.
- There will be a small amount of primitive-level duplication *between the two
  foundations*. This is the intentional price of keeping each independently
  portable. Do **not** try to unify them by adding a dependency either way.

Feature-specific content that stays in the feature packages: inventory/quest/
loot renderers, class/skill/attribute (Build), race/class option content
(Creation), icon sets, and each feature's `*State` model. MetalUI provides the
frame + list/grid mechanics; features provide row/cell content via closures.

---

## 14. Shaders to author

| File | Functions | Replaces |
|------|-----------|----------|
| `MUIPanel.metal` | `mui_panel_vertex`, `mui_panel_fragment` (SDF rounded rect, optional border) | `WindowShader.metal`, `MenuSubWindow.metal`, `Build*/Creation*` window + sub-window shaders |
| `MUIText.metal` | `mui_text_vertex`, `mui_text_fragment` (atlas sample) | `MenuCategoryDisplay.metal` + `Build*/Creation*` category text |
| `MUIIndicator.metal` | `mui_indicator_vertex`, `mui_indicator_fragment` | `*SubCategoryIndicator.metal` (all three) |

Uniform structs shared via `MUICommon.h`. Blending matches the current setup
(premultiplied-over: `sourceAlpha` / `oneMinusSourceAlpha` on RGB and alpha, per
`MenuWindowRenderer.buildPipeline`).

List/grid *icon* shaders (quest icons, skill icons) are **not** unified in v1 —
their icon sets are genuinely feature-specific; leave them in the features.

---

## 15. Integration (how a feature adopts MetalUI)

1. Feature package adds `.package(path: "../MetalUI")` and the `MetalUI`
   product dependency (done in the Xcode UI — see §17).
2. Feature replaces its stack of Metal renderer views with one `MUIView`:

```swift
MUIView(scene: { menuBody(menuState) },
        metrics: .init(mode: menuState.menuMode, anchors: gameHUDAnchors),
        theme: .game,
        input: menuInputAdapter)          // forwards ControllerModel → MUIInputEvent
```

3. Feature deletes its window/sub-window/category/indicator/action-hint
   renderers + shaders; keeps only content row/cell builders and its `*State`.

---

## 16. Phased plan (for Fable)

Build the core first, prove it in isolation, then migrate the *simplest* screen
end-to-end before touching the animation-heavy ones.

- **Phase 0 — Core + harness (no game changes).** `MUIGeometry`, `MUILayout`,
  `MUITheme`, `MUIDrawList`, `MUIRenderer`, `MUIShaderLibrary`, `MUIFontAtlas`,
  `MUIPanel`/`MUIText` widgets, `MUIView`. Validate with an in-package SwiftUI
  `#Preview`/demo: one panel + a text run + a themed sub-window. Unit-test
  `Core/` (layout, metrics parity vs the ported `MenuLayoutMetrics`, focus nav)
  with no GPU. **Gate:** demo renders; metrics tests match old values.
  **DONE 2026-08-23** — gates verified by offscreen pixel tests + metrics
  parity suite; snapshot tools can't capture presented Metal drawables, so
  visual verification uses `MUIRenderer.renderImage` (also the Phase 2
  diffing harness).
- **Phase 1 — Focus + one real widget.** `MUIFocusEngine`, `MUIInput`,
  `MUISelectionIndicator`, `MUICategoryBar`, `MUIActionHint`. Demo: a category
  bar navigable by injected `MUIInputEvent`, with animated selection.
  **DONE 2026-08-23** — plus `MUIAnimation`/`MUIRetainedStore` (§12) and the
  dedicated `MUIIndicator.metal`. Gate proven by `MUIPhase1GateTests`:
  injected move/confirm/pointer events change focus + selection and the
  underline glides in verified pixels. Input vocabulary gained
  `.categoryNext`/`.categoryPrevious` (the bumper paging in
  `BuildNavigationDelegate`), surfaced via `MUIFocusEngine.onUnhandled`.
- **Phase 2 — Pilot migration: CreationFeature.** It is the simplest, HUD-un-
  flanked, most self-contained screen. Port it fully to `MUIView` behind a
  feature flag; diff visually against the current screen. **Gate:** pixel-parity
  + gamepad/touch parity on Creation.
  **LANDED 2026-08-24** — `CreationMUIScreen` (CreationFeature/Views/
  CreationMUIView.swift) behind `CreationState.useMetalUI` (default true;
  legacy path intact for A/B). MetalUI grew what the pilot exposed:
  `MUIContext.measureText` (atlas-backed), `MUICategoryBarLayout
  .selectedCentered` (legacy selected-centered tabs at dual font sizes),
  `.lineCenter` text alignment (legacy centering math), and
  `MUICustomContent` — the encoder hook that lets feature-owned Metal
  content (icon row, options grid, class card, SDF hints) draw inside the
  single MUIView pass between the panel and indicator batches. Parity notes
  recorded in the file header: legacy computes FLANKED gamepad metrics on
  this HUD-less screen and centers on viewport midX — reproduced, not
  fixed. Final visual sign-off: in-app A/B via the flag.
- **Phase 3 — MenuFeature + ActionFeature (Build).** These are HUD-flanked and
  animation-heavy. Migrate window/sub-window/category/indicator/hint; keep
  inventory/quest/skill/attribute content as injected row/cell builders.
  **LANDED 2026-08-24** — `MenuMUIScreen` (MenuFeature, behind
  `MenuState.useMetalUI`) and `BuildMUIScreen` (ActionFeature, behind
  `BuildState.useMetalUI`), both default true with the legacy stacks intact
  for A/B. Chrome → MetalUI (incl. Menu's single/dual sub-window layouts,
  Build's dynamic skill-point hints via MUIActionHint, both screens'
  category text via MUICategoryBar .selectedCentered with the feature
  fonts). Content via MUICustomContent hooks: Menu keeps icon row, coin
  counter, inventory/quest/settings/data renderers (nav-routing brain moved
  from MenuRenderer into MenuMUIController); Build keeps icon row, list,
  attribute/skill detail (BuildMUIController). Creation's Phase 4 cleanup
  is done (legacy CreationRenderer + 6 renderers + 6 shaders deleted);
  Menu/Build cleanup follows their sign-off. Note: MUICustomDrawInfo
  carries `device` — never call encoder.device (AGX proxies crash under
  preview JIT).
- **Phase 4 — Cleanup.** Delete the dead renderers/shaders from all three
  features; confirm `MenuLayoutMetrics` no longer needed in the engine (or leave
  a thin shim if the engine HUD still references constants). Update the docs
  index tables.
  **DONE 2026-08-24** — deleted per feature: Creation (CreationRenderer +
  Window/SubWindow/CategoryDisplay/SubCategoryIndicator/CategoryTab/
  OptionSlot renderers + 6 shaders), Menu (MenuRenderer/MetalMenuView +
  Window/SubWindow/CategoryDisplay/SubCategoryIndicator/ActionHint
  renderers + MenuSubCategoryIndicator.metal; shared types rescued into
  MenuRenderTypes.swift), Build (BuildRenderer/MetalBuildView +
  CategoryDisplay/ActionHint/SubCategoryIndicator/SubWindow/ClassContent
  renderers + BuildShader/BuildSubWindow/BuildSubCategoryIndicator/
  ClassContent .metal). All useMetalUI flags removed — MetalUI is the only
  path. `MenuLayoutMetrics` stays in the engine: still public API with one
  content consumer (InventoryContentRenderer) and the HUD anchor constants.

Each phase is an independent, shippable cutover — the same incremental pattern
used for the feature-package and engine migrations.

---

## 17. Groundwork / handoff checklist

- [x] Create the `MetalUI` package skeleton at `../MetalUI` with the
      `Package.swift` in §4 (zero dependencies). *(Done 2026-08-23. Deviation:
      only `Resources/` is declared — `.metal` in `Shaders/` compiles into
      `Bundle.module` automatically, mirroring MenuFeature's proven setup.)*
- [x] Stub the file tree in §4; land Phase 0. *(Done 2026-08-23 — Core,
      Render, MUIPanel/MUIText, MUIView + #Preview demo; 34 tests pass incl.
      metrics parity vs the engine original. Focus/Input/Animation and the
      remaining widgets are Phase 1 per §16.)*
- [ ] **Add the package to the Xcode workspace and wire feature dependencies via
      the Xcode UI** — per project rule, do **not** hand-edit `.pbxproj` /
      workspace files, and Xcode is open. (Memory: `never-edit-pbxproj-directly`.)
- [x] After Phase 0 builds, verify shaders actually landed in `Bundle.module`
      (grep the build products / confirm `MUIShaderLibrary.make` returns
      non-nil) before trusting a green build. (Memory:
      `xcodeupdate-edits-can-silently-revert`.) *(Verified 2026-08-23:
      `default.metallib` present in the built bundle; MUIShaderSmokeTests
      loads it, resolves all four functions, and builds both pipelines.)*
- [x] Keep `Core/` GPU-free so its tests run in CI without a device.
      *(Core imports simd/Foundation only; GPU smoke tests skip without a
      Metal device.)*

---

## 18. Open decisions for the implementer

1. **SDF vs coverage font atlas** in v1 (§7). Recommendation: SDF for scale
   crispness; coverage acceptable as a stopgap if flagged.
2. **Where the base metrics constants live** — `MUITheme` vs `MUIMenuMetrics`.
   Recommendation: metrics own layout numbers, theme owns colors/fonts; cross-
   reference, don't duplicate.
3. **Retained store keying** — string ids vs hashed path. Recommendation: typed
   `MUIID` wrapping a string now; optimize later if profiling demands.
4. **Whether `MUIView` drives its own display link** or the host ticks it.
   Recommendation: `MTKView`'s built-in paused/`enableSetNeedsDisplay` control;
   default to continuous while a menu is open, paused otherwise, to save power.

---

## 19. Desktop / AppKit layer (added 2026-11-25)

MediaTool uses MetalUI as its whole app UI: an AppKit window hosting one Metal
view, no SwiftUI. That revises the §1 non-goal ("replacing SwiftUI") for
full-window desktop hosts. Everything below is **additive**: a game screen that
uses none of it renders exactly as before, and the original 60 tests still pass
(71 in total).

| Area | Addition |
|------|----------|
| Scale | `MUIRenderer.contentScale` (default 1 = lay out in drawable pixels, as before). Desktop hosts set the backing scale to lay out in points; glyph atlases are baked at that scale |
| Ordering | The draw list is split into segments at clip changes and `.layer` breaks (`MUIDrawList.beginLayer`, `MUILayer`). Within a segment: panels → images → custom → indicators → text. No clips/layers = one segment = the original batching |
| Clipping | `.clip` is implemented with scissor rects (nested clips intersect). `MUIFocusEngine.pushClip` cuts focusable frames to the visible part |
| Images | `.image(MUIImageCmd)` + `MUIImage` widget + `MUIImage.metal`; `MUIImageSource` (file with downsampling, or a preloaded `CGImage`); fill/fit/`fitBottomLeading`/stretch, rounded corners, template tint (SF Symbols). `MUITextureCache` decodes files off the main thread, keeps a byte budget (`MUIRenderer.imageMemoryBudget`, 256 MB — full-screen backdrops are several MB each) as well as a count limit, and retries failed loads after 30 s |
| Text | Any Unicode: glyphs not in the prebaked Latin set are baked on demand, with CoreText font fallback. `MUIFont.system(pointSize:weight:monospacedDigits:)`. `MUIContext.truncate` (tail/middle) and `wrap`. `MUIText(in: rect, alignment:, truncation:)` |
| Glyph alignment | Glyph ink boxes are snapped to whole atlas pixels when baked, and quads snap to the pixel grid when drawn (baseline once per run, x per glyph). The original atlas rounded cell sizes but placed quads from unrounded bounds, which shifted each letter vertically by its own fraction of a pixel (a wavy baseline) |
| Input | Focus engine: `hoveredID`, `pressedID`, `isHovered/isPressed`, `pointerExited()`, `focusVisible` (focus ring after keyboard nav), and `register(id:frame:onActivate:)` for per-widget actions |
| Scrolling | `MUIScrollEngine` (retained offsets, routes scroll deltas to the region under the pointer) + `MUIScrollView` (clipped content, overlay indicator) |
| Widgets | `MUIGroup`, `MUIClip`, `MUILayer`, `MUIScrollView`, `MUIButton` (+ `MUIControlStyle`), `MUIToggle`, `MUIProgressBar` (determinate/indeterminate), `MUIActivityIndicator` |
| Redraw on demand | `MUIContext.requestRedraw()`, `MUIRetainedStore.hasActiveAnimations`, `MUIRenderer.onNeedsRedraw` |
| AppKit host | `MUIHostView` (`AppKit/`): an `MTKView` that draws only when needed (scene built inside `withObservationTracking`; input, animations, image loads), maps mouse / scroll wheel / arrow keys / Return / Escape to MetalUI input, and reports file drags/drops |

Tests: `MUIDesktopTests` covers the scroll engine, pointer semantics, clipped
hit-testing, text fitting, and pixel-verified Retina scale, clipping, layers,
images, on-demand glyphs, and the scroll view.

---

## 20. UIKit layer (added 2026-11-25)

VideoPlayer also dropped SwiftUI: its whole UI on iPadOS, iOS, tvOS, and macOS
is one Metal view. The UIKit side gets a counterpart of the §19 AppKit host.
All additions are additive (MediaTool is unaffected).

| Area | Addition |
|------|----------|
| UIKit host | `MUIHostView` (`UIKit/MUIHostView+UIKit.swift`, iOS + tvOS): the same on-demand `MTKView` contract as the AppKit host, laid out in points at `traitCollection.displayScale`. `layoutSafeAreaInsets` exposes the safe area in layout space |
| Touch (iOS) | Tap → `pointerDown`/`pointerUp`; a drag past `dragThreshold` cancels the press and scrolls (scroll view under the finger, else `.scroll` for `MUIGrid`) with flick momentum; pointer hover → `pointerMoved`; hardware keys → move / confirm / cancel. `onTouchDown` lets the host consume a touch (tap outside a modal) |
| Remote (tvOS) | Touch-surface pan → `.move`: one step per `swipeStep` (340 pt) of travel, axis-locked per gesture, so long swipes glide; a short flick (> 60 pt or > 700 pt/s) moves once. D-pad clicks → `.move`, Select → `.confirm`, Play/Pause → `.secondary`, Menu → `.cancel` only while `capturesMenuPress()` is true (otherwise the system takes the app Home). The view is focusable so presses reach it |
| Clipped focusables | `register(id:frame:keepsWhenClipped: true)`: a region fully outside the current focus clip still takes part in directional navigation at its real frame (so ↑ can reach a scrolled-away shelf), but is never pointer-hit-tested |
| Grid reveal | `MUIGrid(revealPadding:)`: space kept around the focused row when scrolling to it, independent of `insets` (for grids whose top inset holds other content). nil keeps the original behavior |
| Focus | `MUIFocusEngine.focus(_:)` (programmatic focus, e.g. into a modal and back) and `cancelPress()` (a touch that became a drag). Spatial navigation prefers candidates inside the 45° cone of the direction (restored after the MediaTool merge dropped it), so → from a tab reaches the next tab rather than a closer item in the row below |
| AppKit host | `onPointerDown` (consume a click, same role as `onTouchDown`); a scroll wheel over no scroll view falls back to `.scroll`, so `MUIGrid` scrolls with the wheel |

---

End of document.

---

## Glass material (`MUIMaterialCmd`), added November 30, 2026

An additive primitive (first used by MediaPlayer): `list.addMaterial(MUIMaterialCmd(rect:cornerRadius:blur:tint:saturation:rim:refraction:))`.

- **Placement:** it draws a pane of glass over everything emitted before it, and acts as a layer break: what's emitted after it draws on top.
- **Render path:** a frame containing glass renders into an offscreen texture. At each glass group the renderer:
  1. ends the pass,
  2. downscales the frame so far to ¼ size (`MPSImageBilinearScale`) and blurs it (`MPSImageGaussianBlur`, kernels cached by sigma),
  3. draws the panes (`Shaders/MUIMaterial.metal`: saturation, tint, edge lens bend, specular rim),
  4. continues the pass on top.
  At the end, the frame is copied to the drawable (`mui_composite_*`).
- **Sharing a blur:** consecutive panes with nothing emitted between them share one blur.
- **Unchanged frames:** frames without glass take the original single-pass path, byte for byte.
- **Fallback:** MSAA targets, or devices without MPS support, draw each pane as its tint made opaque.
- **Tests:** `MUIGPUTypeTests.materialInstanceLayout`, `MUIOffscreenRenderTests.glassPixels`.


---

## Menu bar layer (`MUIStatusItem`, `MUIPanelWindow`), added December 15, 2026

Additive AppKit pieces for menu bar apps with no SwiftUI (first used by SystemView). Nothing existing changed.

| Type | What it is |
|------|------------|
| `MUIStatusItem` (`AppKit/MUIStatusItem.swift`) | An `NSStatusItem` whose button image is a MetalUI scene. It owns a small `MUIRenderer` and renders offscreen (`renderImage`) at the bar's backing scale, laid out in points (`width × NSStatusBar.thickness`). |
| `MUIMenuBarAppearance` | `.light` / `.dark` for the bar the item is on, with `foreground`, `secondary` and `track` colors for non-template scenes. `track` is a quiet fill for empty meter or bar space. Its alpha is tuned per appearance (light 0.45, dark 0.18) so it reads about equally on both bars. |
| `MUIPanelWindow` (`AppKit/MUIPanelWindow.swift`) | A borderless, non-activating `NSPanel` for dropdowns: one transparent `MUIHostView` over a system material (`.material(.popover)` by default) or a flat `.color(_)`, with rounded corners and a shadow. |

**`MUIStatusItem` behavior**
- **Redraws on demand.** The scene is built inside `withObservationTracking`, so a change to `@Observable` state it read re-renders the image. The renderer's `onNeedsRedraw` (animations), appearance flips (KVO on `effectiveAppearance`), screen changes, `width` changes and `setNeedsDisplay()` also redraw. Changes in one run-loop turn coalesce into one render. `render()` draws synchronously.
- **`isTemplate`:** the system tints the image to match the bar (only alpha counts) and draws the pressed state. Colored content (graphs, status dots) sets it to false and reads `appearance`.
- **Clicks:** `onClick` and `onRightClick`. A control-click counts as a right click, and without a right-click handler it falls back to `onClick`.
- **Idle means idle.** AppKit fires the button's `effectiveAppearance` KVO spuriously, including whenever its image is set. Only a real light/dark change re-renders; without that guard each render scheduled the next and an idle item used ~70% CPU. `MUIMenuBarTests.statusItemStaysIdle` locks this in.
- **Unchanged frames are skipped.** `render()` uses `renderImageIfChanged`. When the scene emits the same commands at the same size as last time (a percentage that didn't move), there's no GPU pass, no readback, and no new button image, so AppKit doesn't relayout the bar. `imageCount` counts the images actually made. In SystemView, two items went from 2.7% to 1.15% of one core.
- **Other:** `screenFrame` gives the button's frame for anchoring, `setHighlighted(_:)` shows the pressed state, and `accessibilityLabel` names the button for VoiceOver (it can't read the image).

**`MUIPanelWindow` behavior**
- **Showing:** `show(below:)` centers the panel under the item, keeps it inside the screen's visible frame (6 pt margin), fades it in, makes it key without activating the app, and highlights the item. Call `toggle(below:)` from `onClick`.
- **Closing:** a click in another app (global monitor), losing key status, Esc (unless a text field is editing, `focus.wantsTextInput`), or `dismiss()`. Each calls `onClose`. A click on the panel's own item first resigns key and closes the panel; `toggle` ignores the reopen for 0.3 s.
- **Sizing:** setting `panelSize` resizes the content. While the panel is shown, it re-anchors under its item.
- **Appearance:** the material follows the window's `appearance`. Hosts with light-on-dark scenes set `NSAppearance(named: .darkAqua)`.

**Tests:** `MUIMenuBarTests`.
- The item image has the right point size, pixel density, template flag and pixels.
- The image re-renders when observed state changes and when `width` changes.
- The appearance colors are correct.
- The panel hosts a transparent view that fills it and resizes with it.
- The panel shows, toggles, and closes on Esc.

A test process's item may get no slot in the bar (its button is off screen). The placement check only runs when the item is really in the bar.

---

## Data widgets (`MUIGraph`, `MUIMeter`, `MUIBarChart`, `MUIHistory`), added December 15, 2026

Additive, first used by SystemView's CPU module. No new shader: everything emits panel rects.

| Type | What it is |
|------|------------|
| `MUIHistory<Element>` (`Core/MUIHistory.swift`) | A fixed-capacity ring buffer of samples, oldest first (`append`, `values`, `last`, `peak` for `Float`). A `Sendable` value type, so an `@Observable` model can hold one and every append is observed. |
| `MUIGraphSeries` | One stacked layer: `values` plus a `color`. NaN, infinity and negative values count as 0. |
| `MUIGraph` (`Widgets/MUIGraph.swift`) | A history graph of stacked series, drawn as columns, with the newest sample at the right edge. |
| `MUIMeter` | A single bar of stacked values (each segment's `values.last`), `.horizontal` (fills left to right) or `.vertical` (fills bottom to top). |

**`MUIGraph` options**
- **`style`:** `.area` (columns touch) or `.bars(gap:)`.
- **`slots`:** the number of columns. Shorter series are right-aligned, so the graph fills from the right as samples arrive; longer ones show only their newest values.
- **`maxValue`:** the value that fills the full height. Stacks above it are clipped.
- **Background and grid:** `background`, `cornerRadius`, `contentInset` (keeps columns inside a rounded background), and `gridLines` (fractions of the height) with `gridColor`.

**Drawing:** everything is drawn with `addCrispPanel` (see "Panel edge anti-aliasing" below). Edges snap to device pixels and draw at full coverage, so graphs stay crisp at menu bar size and adjacent columns share exact edges without seams.

**`MUIMeter` drawing:** each segment is one rounded fill from the meter's start to its own end, drawn longest first. Only the outer ends are fully round, and the joins are soft.

**`MUIBarChart`:** one vertical bar per value, in groups (for example, per-core load grouped by core kind). Every bar draws its `track`, so idle bars stay visible. The fill is a vertical `MUIMeter`. Each group has one color, `colors[group]`, and the last color repeats when there are more groups than colors. Bars are evenly spread across the frame with `barGap` between bars and `groupGap` between groups, and their edges snap to pixels. Two helpers support layout:
- `fittingWidth(groupSizes:barWidth:barGap:groupGap:)` returns the frame width for a given bar width, for sizing a status item.
- `groupFrames(in:groupSizes:barGap:groupGap:)` returns each group's rect, for placing labels above the groups.

**Fonts:** `MUIFont.system(pointSize:monospacedDigits:)` was added: regular weight with tabular digits, for numbers that update in place. Before, you had to spell out `weight: .regular`.

**Tests:** `MUIGraphTests`. They cover ring-buffer order and overflow, right alignment and stacking, value clamping and cleaning, pixel snapping with shared edges at 2×, bars, background and grid, long series, stacked and vertical meters, bar-chart width and group frames, per-bar tracks and fills, bar pixel snapping, and one offscreen pixel check.

### Panel edge anti-aliasing: designed around (shader unchanged)

`mui_panel_fragment` fades alpha over the band from one pixel *inside* the edge to the edge (`1 - smoothstep(-aa, 0, dist)`), and the quad ends at the shape. So a plain panel's outermost pixel ring draws at about 25% alpha, even when the rect is pixel-aligned. Measured at 1×: a 1 px hairline gives alpha 64 of 255, and two rects sharing an edge give 64 and 64 at the seam.

**Decision (December 15, 2026): don't change the shader.** A shader change would alter edges in every app that uses MetalUI. The fix is opt-in geometry instead, in `Core/MUIPixelGrid.swift`:
- **`MUIDrawList.addCrispPanel(_:cornerRadius:color:context:)`:** snaps each edge to the device pixel grid, then grows the quad by half a device pixel (and the radius by the same, when rounded). The fade then sits centered on the intended edge. Measured at 1× and 2×: edge pixels draw at 255 and the next pixel out at 0. A whole-pixel outset is wrong: it bleeds a 64 ring. Shared edges don't double-cover, because the neighbor's grown quad stops exactly at this rect's first pixel center. Rects that snap to zero size, and clear colors, are skipped.
- **`MUIRule(id:origin:length:axis:color:thickness:)`:** a crisp divider or guide, one device pixel thick by default.
- **Users:** `MUIGraph` (background, grid, columns), `MUIMeter` (track and fills; the frame is snapped first), and `MUIBarChart` (through its meters) all draw crisp.
- **Unchanged:** `MUIPanel` and the older widgets, so existing apps render exactly as before.
- **When to use which:** use crisp panels for anything that must line up (dividers, data, shared edges). Plain panels still suit soft chrome.

Tests in `MUIGraphTests`: snap-and-grow geometry, `MUIRule` thickness, and an offscreen render at 1× and 2× checking a full-alpha hairline, seam-free graph columns and no bleed. The geometry tests remove the half-pixel growth, so they still assert the intended layout.

## Rows and change detection (`MUIValueRow`, `renderImageIfChanged`), added December 15, 2026

Additive, first used by SystemView's RAM module.

**`MUIValueRow`** (`Widgets/MUIValueRow.swift`): one "label … value" line, the building block of stats panels and legends. `init(id:frame:label:value:swatch:labelFont:valueFont:labelColor:valueColor:)`.
- **Value:** right-aligned and always shown in full (measured, tabular digits by default).
- **Label:** takes the room that's left (minus `gap`, 8 pt) and truncates with "…". It is dropped when there's no room.
- **Swatch:** an optional crisp dot (`swatchSize` 7 pt, then `swatchSpacing` 5 pt) for legend rows keyed to a graph or meter color.

**Change detection**
- **Equatable commands:** `MUIPanelCmd`, `MUITextCmd`, `MUIIndicatorCmd` and `MUIMaterialCmd` are now `Equatable`.
- **`MUIDrawList.drawsSame(as:)`** compares two lists command for command. Lists with images or custom content never compare equal, because their payloads can't be compared.
- **`MUIRenderer.renderImageIfChanged(size:) -> OffscreenFrame`** returns `.image`, `.unchanged` or `.failed`. It always builds the scene, so observation tracking and focus stay current. It skips the GPU pass and readback when the commands and pixel size match the previous call. `renderImage` resets the comparison.
- **Use it for** offscreen hosts that redraw on a timer but rarely change, such as menu bar items. MTKView hosts don't need it, because they already draw on demand.
- **Offscreen target reuse:** `renderImage` and `renderImageIfChanged` keep their render texture while the pixel size stays the same. Menu bar items render the same size every second, so this skips an allocation per frame. When `render` exits before completing a pass (an empty scene, a GPU failure), the image is transparent instead of a stale copy of the reused target (`completedPass`; tested by `reusedTargetNeverShowsThePreviousFrame`).
- **`MUIGraph(values:…)` gained `gridLines:` and `gridColor:`** (defaulted), matching the multi-series initializer.

**Tests:** `MUIValueRowTests` cover value placement, label truncation, and dropping the label. `MUIChangeDetectionTests` cover list comparison, and the renderer skipping unchanged frames but rendering after a change in commands or size, or after a reset. `MUIMenuBarTests.statusItemSkipsUnchangedFrames` checks that the item keeps the same image object.

## Mirrored graphs and scales (`MUIMirroredGraph`, `MUIGraph.baseline`, `niceMaximum`), added December 15, 2026

Additive, first used by SystemView's Network module.

- **`MUIGraph.baseline`** is `.bottom` (the default: columns rise) or `.top` (columns hang from the top edge). Grid fractions count from the baseline.
- **`MUIMirroredGraph(id:frame:upper:lower:slots:maxValue:background:cornerRadius:contentInset:axisColor:)`** shows two histories around a center line: `upper` rises from it and `lower` hangs below (download over upload, read over write).
  - Both halves share `maxValue`, so their heights compare directly.
  - The halves meet on a device pixel, and the axis line covers the seam.
  - It is built from two `MUIGraph`s, so it inherits crisp edges and pixel snapping.
- **`MUIGraph.niceMaximum(_:minimum:)`** returns the smallest scale of 1, 2 or 5 × 10ⁿ at or above a value, never below `minimum`. Graphs with no natural maximum (throughput) then step between round scales instead of jittering with every new peak.

**Tests** (`MUIGraphTests`): the top baseline hangs and stacks downward; `niceMaximum` steps through 1-2-5 and handles minimum and infinity; the mirrored graph splits at the middle with the axis on the seam.

## Settings windows (`MUIWindow`, `MUISegmentedControl`), added December 16, 2026

Additive, first used by SystemView's Settings window.

- **`MUIWindow`** (`AppKit/MUIWindow.swift`): an `NSWindow` subclass (titled, closable, miniaturizable) whose content is an `NSVisualEffectView` (`.windowBackground` material) under a transparent `MUIHostView`. Set `scene` like any host.
  - `show()` centers the window the first time, activates the app (accessory apps included) and makes the window key.
  - **Esc** and **⌘W** close it, so it works in apps without a main menu. `onClose` fires on every close.
- **`MUISegmentedControl(id:frame:segments:selectedIndex:isEnabled:font:trackColor:selectionColor:foreground:selectedForeground:action:)`** (`Widgets/MUIControls.swift`): equal-width segments on a track, with an animated selection pill.
  - Each segment registers its own focus target (`segmentID(_:)`), so keyboard focus can move between segments; `segmentFrame(_:)` gives a segment's rect.
  - `isEnabled: false` dims the control and ignores clicks.

**Tests** (`MUISettingsControlsTests`): segment layout and clicks, the disabled state, and the window closing on Esc and ⌘W.

## Compact readouts (`MUILevelGauge`, `MUIStackedText`), added December 16, 2026

Additive, first used by SystemView's Compact menu bar style (`C P U [▯]`).

- **`MUILevelGauge(id:frame:segments:axis:maxValue:outlineColor:outlineWidth:cornerRadius:inset:track:)`** (`Widgets/MUILevelGauge.swift`, plus a single-`value:color:` init): an outlined, battery-style gauge. The fill is an `MUIMeter` (vertical by default, so it rises from the bottom) placed `outlineWidth + inset` inside the outline. `fillFrame(context:)` returns where the fill goes.
- **`MUIStackedText(id:_:font:in:color:)`**: a short label written top to bottom, one character per line, centered; the lines share the frame's height.
- **`addCrispPanel` gained `borderWidth:` and `borderColor:`** (defaulted). The border band is widened by the same half pixel as the quad, so its inner edge also lands on a device pixel. With a clear fill, the panel is an outline only.

**Tests** (`MUILevelGaugeTests`): outline-only crisp panels, the fill's position and height, an empty gauge, and stacked-text line positions.
