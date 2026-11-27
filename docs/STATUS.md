# Status

Updated 2026-11-27 (overnight session). All items below are built, tested and committed.

## Done

- **M0** project, geometry kernel, document model with undo, Metal viewport.
- **M1** SketchMesh (lines split faces, loops form faces, holes/islands, push/pull,
  coplanar merge), inference engine (endpoints, midpoints, edges, faces, axes),
  select/line/rectangle/push-pull/move/eraser/paint/tape tools, typed values, groups,
  context editing, saved scenes, interior cut with adjustable height.
- **M2** parametric walls with mitred corners, exterior/interior types, gable top
  profiles; openings with shapes (rectangle, trapezoid, triangle, circle, arch, gable),
  hinge and swing; room detection per level; levels and floor selector; slabs with
  openings; gable roof; dimensions.
- **Rules** expression language, JSON TEK17 rule set (rooms, daylight, escape windows,
  door widths, bathroom turning circle, storage, ventilation info, stairs, handrails),
  roof-aware room heights, usable area (1.9 m rule), BRA per level (NS 3940).
- **M3** stair solver and generator (straight, L, U) with handrails; cabinets (base,
  drawer, sink, wall, tall) with carcass panels, fronts, drawers, worktops; cabinet tool
  snapping to walls and neighbours.
- **M4** quantities: wall framing and cladding, slab joists/concrete, stair parts,
  cabinet panels and hardware, 1D cutting stock and 2D sheet nesting, CSV; plan
  drawings (wall cuts, swings, windows, stairs, voids, labels, dimension chains); PDF and
  DXF export; TEK17 report and cut-list report with nesting diagrams.
- **Reference house** `briscadctl house`: three storeys transcribed from the owner's
  plans, section and facades; room areas within 2 % of the drawings.

- **Underlays** image or PDF page import with two-point calibration, rendered on the
  active floor with opacity; traced with the normal tools.
- **Elevations and sections** painter's-order hidden-line drawings of the whole model
  (facades, sections at any depth) with glass in openings and level lines.

- **Tools** rotate (X), move-with-copy (option), duplicate (⌘D), window/crossing box
  select, paint (B) with palette, tape measure (Q) creating dimension objects.
- **Import/export** DXF import as snappable line work per layer; OBJ/STL via Model I/O;
  USDA/USDZ with an own writer; facades and sections as PDF; door and window schedule.
- **Winder stairs** (L-shaped with three winders), used for the house's main stair.
- Mesh cache for parametric objects; UI strings in Norwegian.
- **Constraint sketches** (`Sketch2D`, Levenberg–Marquardt `SketchSolver`): horizontal,
  vertical, length, distance, parallel, perpendicular, angle, equal length, point on line.
  Sketch tool (S) with automatic constraints and typed driving dimensions; walls generated
  from the sketch's chains and regenerated on every change, openings kept by sketch line.
- Room detection and TEK17 evaluation memoised per document change (was recomputed on
  every mouse move; the facts builder itself went from ~860 ms to ~50 ms on the house).

## Not yet

- Vector PDF underlay import; sketch arcs/circles and dragging sketch points.
- Cabinet-run elevations with codes (sections cover the geometry).
- SKP and IFC export; spiral stairs; openings that cross a wall corner.
- Materials with textures; shadows; styles beyond shaded-with-edges.
- Notarisation and an updater.

## Verification

- `swift test` in `Packages/BriscadKit`: 125 tests across 29 suites, including fuzz tests
  of the sketch kernel.
- `briscadctl rooms/plan/report/cutlist` on the reference house produce the expected
  rooms, areas, drawings and reports (PDFs rendered and inspected).
- The app was launched and screenshotted for every milestone; interaction with the
  mouse was not scripted, so the tools are covered by headless tests driving the same
  tool code with synthetic events.
