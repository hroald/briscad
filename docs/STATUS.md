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
- **Openings across wall corners** (glass corners): each face is cut to its own extent
  and the jamb follows the mitre. Touching openings are kept apart by a hair.
- **Balanced winders**, quarter and half turn: `StairSpec.winderCount` turning treads whose
  risers rotate evenly and keep the going along a walking line (`walkingLineOffset`) that
  continues into both flights; `.uShapedWinder` fans 180° around an open core of
  `flightGap` width; handrails follow the fan.
- **Oven tower** cabinet kind (two built-in ovens, drawer below, door above) and the
  reference kitchen as a U along three walls with the island in the middle.
- **Materials and textures**: a built-in library (plaster, cladding, parquet, tiles, concrete,
  brick, decking, roof tiles, stone, fronts, steel, glass) with procedural seamless textures
  sampled triplanar in world space. Every mesh triangle carries a material slot, so walls
  (inside/outside/top), floors (floor/ceiling/edge), roofs, stairs and cabinets
  (carcass/fronts/worktop/appliances/plinth/handles/glass) take separate materials; the paint
  tool applies a material to the part under the cursor (alt-click samples), the inspector lists
  every part. Toggles for textures, window glass and door leaves.
- **Glass and doors in 3D**: windows get panes and frames (mullions/transoms), doors get a
  leaf with an opening angle (closed by default); glass is drawn translucent.
- **Kitchen builder** (`KitchenBuilder`, `KitchenPresets`, `KitchenStyle`): cabinets along
  runs with one continuous worktop per stretch (a `.worktop` slab with sink and hob cut-outs),
  splash-backs, wall cabinets up to the ceiling, blind corner cabinets, bar handles; appliance
  cabinets with modelled parts: sink with tap, oven with glass door and controls, microwave,
  induction hob with integrated downdraft extractor. Four preset layouts (U with island, L
  with island, galley, straight with island) in four styles, via Edit › Sett inn kjøkken or
  `briscadctl kitchen`.
- Eye-level tool (H): camera at a person's eye height with look-around and walking;
  `BRISCAD_CAMERA="ex,ey,ez,tx,ty,tz"` places the camera at launch (screenshots).
- Side bar with navigation, measuring and editing tools and the view toggles; creation tools
  on top, one tooltip per tool; the object list is grouped by floor.
- Room name/area labels can be hidden (toolbar, Vis menu ⇧⌘R, `BRISCAD_LABELS=0`).
- **Mullions and transoms** on openings (`WallOpening.mullions/transoms/barWidth`) as frame
  bars at mid-wall, clipped to the opening shape; editable in the inspector.
- **Constraint sketches** (`Sketch2D`, Levenberg–Marquardt `SketchSolver`): horizontal,
  vertical, length, distance, parallel, perpendicular, angle, equal length, point on line.
  Sketch tool (S) with automatic constraints and typed driving dimensions; walls generated
  from the sketch's chains and regenerated on every change, openings kept by sketch line.
- Room detection and TEK17 evaluation memoised per document change (was recomputed on
  every mouse move; the facts builder itself went from ~860 ms to ~50 ms on the house).

## Reference house fidelity (2026-11-27 reassessment)

The house in `briscadctl house` is transcribed from the architect's vector PDFs with
`Tools/pdfvec` (CoreGraphics scanner + mm converters), not from pixels or dimension
strings. Measured: floors at 0 / 2670 / 5120, walls 2370 / 2300 / knee 1445 outside and
1560 inside, roof underside rising 2073 over 4500 (24.7°, although the section says 30°),
500 overhang and the south slope carried 2 m over the terrace east of x = 3400. Ground
floor windows 800 × 1400 with the sill at 870, bath windows 800 × 1300 at 900, the second
floor's glass corner and west windows floor to ceiling, east window 1000 × 2000 from the
floor, loft gable glazing in three panes per gable with a post at the ridge. Stair 1→2 is a
1000 wide half-turn winder (north along x 8800–9800, twelve treads fanning around the
850 × 650 core, back south along x 6950–7950; 15 risers); stair 2→3 a 650 wide winder from x ≈ 8860 east, turning north along the
bedroom wall to y = 3500 (14 risers). Room areas agree with the drawing labels within
0.3 m². The glass corner's openings run into the wall mitre (100 post as drawn), both stairs
use balanced winders, and the gable glazing and east window carry their transoms. The only
remaining deviation: the future bedroom wall is dashed on the drawing and not modelled.

## Not yet

- Vector PDF underlay import; sketch arcs/circles and dragging sketch points.
- Cabinet-run elevations with codes (sections cover the geometry).
- SKP and IFC export; spiral stairs; dashed/future walls as a wall state.
- Image textures from files; shadows; styles beyond shaded-with-edges.
- Notarisation and an updater.

## Verification

- `swift test` in `Packages/BriscadKit`: 126 tests across 30 suites, including fuzz tests
  of the sketch kernel.
- `briscadctl rooms/plan/report/cutlist` on the reference house produce the expected
  rooms, areas, drawings and reports (PDFs rendered and inspected).
- The app was launched and screenshotted for every milestone; interaction with the
  mouse was not scripted, so the tools are covered by headless tests driving the same
  tool code with synthetic events.
