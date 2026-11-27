# Briscad

Native macOS CAD for house interiors. See `docs/PLAN.md` for the full build plan.

## Building

Requirements: Xcode 26, [xcodegen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

```sh
xcodegen generate            # creates Briscad.xcodeproj (not committed)
open Briscad.xcodeproj       # or:
xcodebuild -scheme Briscad -configuration Debug build
```

Kernel packages (no UI) build and test from the command line:

```sh
cd Packages/BriscadKit && swift test
```

## Layout

- `App/` SwiftUI/AppKit application: document, viewport, inspector.
- `Packages/BriscadKit/` platform-independent kernel: `BriscadCore` (units, ids,
  tolerance), `BriscadGeometry` (vectors, planes, polygons, meshes), `BriscadModel`
  (entities, transactions, undo, file format), `BriscadRender` (Metal renderer, camera).
- `docs/` plan and design notes.
