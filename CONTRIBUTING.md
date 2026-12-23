# Contributing to MetalUI

Thanks for helping. Bug reports, fixes, new widgets and documentation improvements are all welcome.

For a larger change, such as a new widget, a new host or a renderer change, open an issue first so we can agree on the approach.

## Building and testing

Open the package in Xcode (`open Package.swift`), or use SwiftPM with the full Xcode toolchain selected:

```sh
swift build
swift test
```

## Design rules

These come from [Docs/MetalUIDesign.md](Docs/MetalUIDesign.md); please read the relevant section before changing an area.

- **Zero package dependencies.** Apple system frameworks only.
- **Widgets are value types.** They describe intent and emit primitives into the draw list; they never own GPU state.
- **Stable IDs.** Retained state (animation, focus, scroll) is keyed by `MUIID`.
- **One renderer.** New drawing goes through the existing draw list and shader library rather than a second pipeline.
- Names start with `MUI`. Swift, 4-space indentation.

## Pull requests

1. Branch from `main`.
2. Keep each pull request to one change, with a short description of what and why.
3. Add or update tests (Swift Testing) for behaviour you change, and make sure `swift test` passes.
4. Document a new widget or host in `Docs/MetalUIDesign.md` and the README's widget list.

By contributing you agree that your work is released under the project's [BSD 3-Clause License](LICENSE).
