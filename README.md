# Briscad

Native macOS CAD for house interiors: SketchUp-style direct modelling plus semantic
building objects (walls, openings, stairs, slabs, roofs, cabinets) that check themselves
against TEK17 and produce cut lists, plan drawings and reports.

See `docs/PLAN.md` for the full build plan and `docs/STATUS.md` for what is done.

## Building

Requirements: Xcode 26, [xcodegen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

```sh
xcodegen generate            # creates Briscad.xcodeproj (not committed)
open Briscad.xcodeproj       # or:
xcodebuild -scheme Briscad -configuration Debug build
```

The kernel packages have no UI and build and test from the command line:

```sh
cd Packages/BriscadKit && swift test
```

After changing the layout of an enum with payloads (for example `ParametricObject`),
run `rm -rf .build` before testing: SwiftPM's incremental build has been seen to keep
stale dependents, which shows up as crashes in unrelated tests.

## Command line

`briscadctl` works on `.briscad` documents without the app:

```sh
swift run briscadctl house  house.briscad          # three-storey reference house
swift run briscadctl rooms  house.briscad          # rooms, BRA and TEK17 results
swift run briscadctl plan   house.briscad plan.pdf # floor plans, one page per level
swift run briscadctl dxf    house.briscad plan     # plan-1.dxf, plan-2.dxf, …
swift run briscadctl report house.briscad tek17.pdf
swift run briscadctl cutlist house.briscad kapp.pdf
swift run briscadctl sketch sketch.briscad         # rough sketch solved to exact walls
swift run briscadctl kitchen uShapeIsland scandinavian-oak k.briscad   # demo room with a preset kitchen
```

## Using the app

- Tools: Space select, L line, R rectangle, P push/pull, M move, E eraser, B paint,
  Q tape measure; W wall, D door, V window, T stair, K cabinet, S sketch. Type a value
  and press Return to give the current tool an exact length (`2400`, `2.4m`, `600;400`).
- Sketch (S), Fusion style: click points roughly; nearly horizontal or vertical lines get
  that constraint, a typed value dimensions the last line (or the one you are about to
  draw), and the whole sketch is re-solved. A chain started on an existing sketch line
  stays on it; type a value right after that first click to set its distance from the
  nearest corner. Walls follow the sketch on every change ("Vegger følger skissen");
  doors and windows placed on them survive re-solving. The sketch's inspector lists every
  line with a lock for dimensioned lengths and lets you remove constraints.
- Eye level (H): click where a person stands and the camera is placed at that person's
  eye height ("Personhøyde" in the options bar, 1800 by default, eye 120 below), looking
  the way you were looking (drag from a normal view to pick the direction). At eye level a
  drag turns your head, scrolling or ↑/↓ walks, ←/→ turns, and a click moves the person.
  "Vis alt" or "Plan" leaves eye level.
- Navigation: with the select tool (Space) or the orbit tool (O) a plain drag orbits;
  right-drag and control-drag orbit in any tool; option-drag, shift-right-drag or
  shift-scroll pan; scroll or pinch zooms; control-scroll orbits on a trackpad; "Plan"
  gives a top-down view of the active floor. Shift-drag with the select tool box-selects
  (left to right: fully inside; right to left: anything touched).
- Move with option held moves a copy; X rotates about a picked centre; ⌘D duplicates.
- Floors: the level menu sets where new walls go; "Innvendig" cuts the model just above
  the active floor so you look into the plan. The cut height is in the options bar.
- Openings may run into a wall corner (glass corners); the jamb follows the mitre. Each
  opening can carry mullions and transoms ("Sprosser", "Tverrposter": comma-separated mm).
- Winder stairs (L and U): "Svingtrinn" sets how many treads turn (3 = plain winders, more
  = balanced winders reaching into the flights); "Ganglinje" is the walking line's distance
  from the inner edge along which the going is kept; a U-stair also takes the open core
  width between its flights.
- "Romareal" in the toolbar (or Vis › Romnavn og areal, ⇧⌘R) hides the room labels.
- Materials: the paint tool (B) applies the material chosen in the options bar to the part
  you click (a wall's inside or outside, a cabinet's fronts, a floor…); alt-click samples.
  The inspector's "Materialer" section lists every part of the selected object. The side
  bar toggles textures, window glass and door leaves; a door's opening angle is set per
  opening in the wall inspector.
- Kitchens: Edit › Sett inn kjøkken inserts a preset layout (U, L, galley, straight; each
  with an island where it fits) in a chosen style at the active floor; move it into place.
  Cabinet kinds include sink, hob with downdraft extractor, blind corner cabinets and oven,
  oven+microwave towers; worktops are continuous slabs with cut-outs.
- Inspector tabs: Objekter (tree and properties), Rom (name and use each room),
  Kontroll (TEK17 results), Mengder (cut list, nesting, CSV export).
- File › Importer underlag: an image, a PDF page (rasterised) or a DXF (line work per
  layer, snappable). Calibrate (C) scales an image underlay by two points and a typed
  distance.
- File › Eksporter: plans as PDF or DXF, facades, 3D model (OBJ, USDZ, STL), TEK17
  report, cut list with nesting diagrams.

Rule values in `Packages/BriscadKit/Sources/BriscadRules/Rules/tek17.json` are marked
`verify: true`; they must be checked against the current regulation before use in an
application.

## Layout

- `App/` SwiftUI/AppKit application: document, viewport, inspector, tool options.
- `Packages/BriscadKit/Sources/`
  - `BriscadCore` units, ids, tolerance
  - `BriscadGeometry` vectors, planes, polygons, triangulation, planar graphs, SketchMesh
  - `BriscadParametric` walls, openings, stairs, slabs, roofs, cabinets, dimensions, rooms
  - `BriscadModel` entities, transactions, undo, levels, file format
  - `BriscadRules` expression language, TEK17 rule set, facts
  - `BriscadQuantities` bill of materials, framing, cabinet panels, nesting
  - `BriscadDrawings` plan drawings, PDF and DXF export, report pages
  - `BriscadReports` compliance and cut-list reports
  - `BriscadRender` Metal renderer, camera, overlays
  - `BriscadTools` picking, inference, all tools
  - `briscadctl` command-line tool
