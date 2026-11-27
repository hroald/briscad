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

## Not yet

- DXF/vector PDF underlay import; constraint sketches.
- Cabinet-run elevations with codes (facades/sections cover the geometry).
- SKP/IFC/USDZ export; DXF import.
- Materials with textures; shadows; styles beyond shaded-with-edges.
- Winder stairs, spiral stairs; openings that cross a wall corner.
- Entity-level mesh cache (parametric meshes are regenerated on every access).
- Notarisation, updater, localisation (UI is a mix of Norwegian and English).

## Verification

- `swift test` in `Packages/BriscadKit`: 111 tests across 23 suites.
- `briscadctl rooms/plan/report/cutlist` on the reference house produce the expected
  rooms, areas, drawings and reports (PDFs rendered and inspected).
- The app was launched and screenshotted for every milestone; interaction with the
  mouse was not scripted, so the tools are covered by headless tests driving the same
  tool code with synthetic events.
