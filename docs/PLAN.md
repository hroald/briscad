# Briscad – build plan

Native macOS CAD for house interiors, inspired by SketchUp's direct-modelling feel, with
semantic building objects (walls, stairs, kitchens) that know how to check themselves
against TEK17 and produce cut lists.

Status: planning document, 2026-11-27. Assumes a team of 1–3 experienced developers.
Numbers quoted from TEK17 are indicative and must be verified against the current text
and *veiledning* from DiBK before they are shipped as rules (see §9).

---

## 1. Vision and scope

**What it is**

- A document-based Mac app (`.briscad` files) where you model interiors in 3D with
  SketchUp-style tools: draw, push/pull, move, inference snapping, groups/components.
- On top of free geometry, a layer of *parametric building objects*: walls with
  construction layers, openings, floors/ceilings, staircases, kitchen cabinets and
  worktops, railings. These regenerate their geometry from parameters.
- Every parametric object also produces *quantities* (bill of materials, cut list) and
  *rule results* (TEK17 / NS 3940 checks), continuously, as you model.
- Input: start from a photographed hand sketch, a scanned plan, or an architect's
  DXF/PDF, placed as a calibrated underlay and traced or auto-converted to walls.
- Output: 2D plans, elevations, sections with dimensions (PDF/DXF), cut lists and
  material lists (PDF/CSV/XLSX), compliance report, 3D export (USDZ/glTF/OBJ/SKP).

**What it is not (v1)**

- Not a full BIM authoring tool (no MEP, no structural analysis, no IFC round-trip).
- Not a NURBS/solid kernel. Polygonal faces only, like SketchUp.
- Not cross-platform. Swift/Metal/AppKit/SwiftUI only. iPad is a possible later port
  because the stack allows it, but it is not a design constraint.
- Not a photorealistic renderer. Good real-time shaded/edge rendering with shadows.

**Primary users**

Carpenters (tømrere), kitchen and stair fitters, small-scale builders and renovators who
need to go from measurement to buildable drawings and cut lists, and who must document
TEK17 compliance in a søknad or for the customer.

---

## 2. The central architectural idea

SketchUp is "dumb" geometry: faces and edges. Everything semantic (cut lists, code
checks) comes from extensions that try to reverse-engineer meaning from geometry. That is
fragile. Briscad inverts this:

```
            parameters  ──►  generator  ──►  { geometry, quantities, rule facts }
                ▲                                     │
                └────── user edits (direct or via inspector) ◄─┘
```

- A **parametric object** (wall, stair, cabinet) is the source of truth. Its generator
  produces a mesh *and* a BOM *and* a set of facts (free width, riser height, room area).
- **Free geometry** (SketchUp-like faces/edges) exists alongside for everything that
  has no parametric type: custom furniture, odd ceiling shapes, site context.
- **Rooms** are derived: detected from the wall graph, then fed to rules (area, height,
  daylight, ventilation).
- A **dependency graph** re-runs generators when their inputs change (move a wall →
  openings follow → room areas update → daylight rule re-evaluates → report updates).

The direct-modelling tools must still work on parametric objects in a SketchUp-ish way:
push/pull on a wall end extends its length, moving a cabinet along a wall snaps to the
neighbouring cabinet, dragging a stair landing changes the run split. Each parametric
type declares which handles it exposes to the direct tools.

---

## 3. Technology stack

| Concern | Choice | Why |
|---|---|---|
| Language | Swift 6.2, strict concurrency | Native, fast, one language for kernel and UI |
| Min macOS | 15 (Sequoia) | Metal 3 everywhere, modern SwiftUI, still covers most Macs |
| App shell | SwiftUI `DocumentGroup` + `ReferenceFileDocument` | Document lifecycle, autosave, versions, undo integration for free |
| Viewport | AppKit `NSView` hosting `MTKView`, wrapped in `NSViewRepresentable` | SwiftUI event handling is too coarse for a CAD viewport (tablet, modifiers, precise trackpad) |
| Rendering | Metal, custom forward renderer | Need edges, hidden-line, section cuts, GPU picking, inference overlays. SceneKit is deprecated; RealityKit fights you on line rendering and picking |
| Math | `simd` (`SIMD3<Double>`, `simd_double4x4`) | Fast, native, no dependency |
| Geometry kernel | Own Swift half-edge mesh (see §5) | SketchUp's interaction model requires owning the topology |
| Booleans | [Manifold](https://github.com/elalish/manifold) via its C API (Apache-2.0) | Robust mesh booleans are a multi-year project in-house; Manifold is proven (OpenSCAD) |
| 2D polygon ops | Clipper2 via Swift C++ interop (Boost licence), or a Swift port | Wall outlines, openings, worktop cutouts, nesting |
| Triangulation | Ear-clipping with holes (earcut port) | Faces with holes → GPU triangles |
| Persistence | File package `.briscad/` with `model.json` (Codable, versioned) + `assets/` | Interiors are small; JSON is debuggable and diff-able. Move to SQLite/GRDB only if size demands |
| Undo | Change-log with inverse ops, bridged to `NSUndoManager` | Tool-independent; works for parametric and free geometry |
| Testing | Swift Testing, golden-file tests, offscreen Metal snapshot tests | Kernel and rules are pure Swift and run on CI without a GPU |
| Localisation | String catalogs, `nb-NO` and `en` from day one | Norwegian terminology in UI and reports |
| Distribution | Developer ID + notarisation, Sparkle for updates. App Store optional later | Keeps C++ deps and file-system access simple |
| PDF output | Core Graphics `CGContext(pdf)` | Native, vector, no dependency |

Deliberately rejected: Qt/C++ (not native), Electron/Three.js (not native, poor precision
and performance for CAD), OpenCASCADE (heavy, B-rep semantics mismatch with the SketchUp
workflow; revisit only if true solids are needed), RealityKit as the main renderer.

---

## 4. Module layout

One Xcode project (generated with xcodegen from `project.yml`), one app target, and one
local SwiftPM package `Packages/BriscadKit` with one target per module below. Everything
below `App` is platform-agnostic Swift with no AppKit import, so it can be tested on the
command line and later reused on iPadOS. A `briscadctl` executable target in the same
package gives headless access (fixtures, inspection, later rule checks and cut lists).

```
briscad/
├── App/                      SwiftUI/AppKit app, document, windows, inspectors, menus
├── Packages/BriscadKit/Sources/
│   ├── BriscadCore/          Units (mm), IDs, tolerances, Result types, logging
│   ├── BriscadGeometry/      Vec/plane/transform, polygons, half-edge mesh, triangulation,
│   │                         ray/plane/segment intersection, BVH, boolean bridge
│   ├── BriscadModel/         Entities, scene graph, definitions/instances, tags, materials,
│   │                         change log, undo, serialisation, dependency graph
│   ├── BriscadParametric/    Generators: wall, opening, slab, ceiling, stair, railing,
│   │                         cabinet, worktop, appliance. Room detection
│   ├── BriscadRules/         Rule engine + rule sets (TEK17, NS 3940, Byggforsk ergonomics)
│   ├── BriscadQuantities/    BOM, cut lists, 1D and 2D nesting, cost
│   ├── BriscadCatalog/       Product/material catalogs (cabinets, doors, windows, lumber,
│   │                         sheets), loaded from JSON bundles
│   ├── BriscadRender/        Metal renderer, GPU buffers, picking, section planes, overlays
│   ├── BriscadTools/         Tool state machines, inference engine, snapping, gizmos
│   ├── BriscadDrawings/      2D view generation (plan/elevation/section), dimensions, sheets
│   └── BriscadIO/            SKP, DXF/DWG, IFC subset, USDZ/glTF/OBJ, PDF, CSV/XLSX,
│                             underlay import (vector + raster, rectification, calibration)
├── ThirdParty/               manifold, clipper2 (as git submodules with thin C/C++ shims)
├── Fixtures/                 Golden models and expected outputs
└── docs/
```

Dependency direction is strictly downward: `App → Tools/Render/Drawings → Parametric/Rules/Quantities → Model → Geometry → Core`.

---

## 5. Geometry kernel

**Units and tolerance.** All lengths are `Double` millimetres. Merge tolerance 0.01 mm
(SketchUp uses 0.001 inch ≈ 0.025 mm). Angular tolerance 1e-6 rad. One global
`Tolerance` value, never ad-hoc epsilons.

**Core types**

- `Vec3`, `Plane`, `Transform` (rigid + scale), `Ray`, `Segment`, `BBox`.
- `Polygon2` with holes, winding, area, point-in-polygon, offset, boolean (via Clipper2).
- `HalfEdgeMesh`: vertices, half-edges, faces with holes (inner loops). This is the
  SketchUp "face-edge" model. Key invariants: coplanar faces, no duplicate vertices
  within tolerance, edges shared by faces, faces created automatically when edges
  close a planar loop.
- `TriMesh`: flat triangle list for rendering, booleans, export.
- `BVH` over triangles for picking and snapping.

**Operations needed by the tools**

- Insert edge into mesh: split existing edges/faces it crosses, detect new closed
  planar loops, create faces, assign holes. This is the heart of the SketchUp feel.
- Push/pull: extrude a face along its normal, merge coplanar neighbours, delete faces
  that collapse to zero.
- Move/rotate/scale a sub-selection with topology healing ("auto-fold" if non-planar).
- Offset face loop, follow-me (sweep), intersect faces (via Manifold or edge/face
  intersection in-mesh).
- Section plane clipping (render-side, plus true cut for drawings).

**Robustness strategy**

- Snap all input to the tolerance grid before topology operations.
- Use Shewchuk-style robust `orient2d`/`orient3d` for predicates (small Swift port).
- Never do booleans in the half-edge mesh. Convert to `TriMesh`, run Manifold, convert
  back with coplanar face merging.
- Fuzz tests: random polygon loops, random extrusions, assert invariants after every op.

---

## 6. Document model

```
Document
 ├── Settings (units display, north, default heights, active rule set)
 ├── Materials, Tags (layers), Scenes (saved views), Sheets (drawings)
 ├── Definitions (reusable: component definitions, catalog items)
 └── Root group
      ├── Group / ComponentInstance  (transform, tag, children)
      ├── FreeGeometry               (HalfEdgeMesh fragment)
      └── ParametricObject           (type, parameters, cached output)
```

- Every entity has a stable `UUID` and a parent. Transforms are local; world transforms
  are computed and cached.
- `ParametricObject.output` is a cache of `{ mesh, quantities, facts }` with a hash of
  the inputs. Generators are pure functions `(params, context) -> Output` and run off
  the main actor.
- **Dependency graph**: objects declare dependencies (opening → wall, cabinet →
  wall + neighbour cabinet, room → set of walls). A topological pass regenerates dirty
  nodes after each transaction.
- **Transactions**: every user action produces one `Transaction` of primitive changes
  (`insert`, `delete`, `setProperty`, `setTransform`, `meshDelta`). Undo replays the
  inverse. Autosave serialises the document; a transaction log makes crash recovery
  possible later.
- **File format**: `Name.briscad/` package. `manifest.json` (schema version),
  `model.json`, `assets/` (textures, imported geometry), `thumbnail.png`. Schema
  migrations are versioned functions from day one.

---

## 7. Rendering and viewport

- Forward renderer in Metal. Passes: shadow map (one directional light, the sun), opaque
  faces (front/back materials like SketchUp), edges (screen-space thick lines via
  instanced quads, with profile edges thicker), transparent faces, section-fill, overlay
  (inference marks, gizmos, dimensions), ID buffer for picking.
- Styles: shaded with edges, hidden line, wireframe, X-ray, monochrome. Section planes
  via clip distances in the fragment shader plus cap fill from a 2D polygon of the cut.
- Camera: perspective and parallel projection, orbit around the pick point under the
  cursor, pan, zoom-to-cursor, zoom extents, standard views, saved scenes. Trackpad
  gestures and Magic Mouse mapped like SketchUp (scroll zoom, middle-drag orbit, shift
  pan).
- Picking: GPU ID buffer for entities, then CPU BVH ray-cast on the candidate for exact
  point/edge/face hit. Must return *what* was hit (vertex, edge, face, parametric
  handle) for inference.
- Scale: target 1M triangles at 60 fps on an M-series Mac. Buffers rebuilt per entity
  on change, not per frame.

---

## 8. Tools and the inference engine

The inference engine is what makes SketchUp feel right. Design it as a standalone module
with its own tests.

**Inference sources** (in priority order): endpoint, midpoint, intersection, on-edge,
on-face, parametric handles (cabinet edge, wall face, stair nosing), axis-aligned
(red/green/blue from the last point), parallel/perpendicular to a hovered edge, from-point
(locked with Shift / arrow keys), grid, tangent/center for arcs. Each returns a
`Snap { point, kind, lockedDirection?, sourceEntity }` with a display glyph and colour.

**Tools** (state machines with `mouseMoved / mouseDown / mouseUp / keyDown / typedValue`):

- Select (click, shift/cmd, window/crossing box, double-click into groups)
- Line, Rectangle, Rotated rectangle, Circle, Arc, Polygon, Freehand (later)
- Push/Pull, Move (with copy, arrays via `*n` / `/n`), Rotate, Scale, Offset, Follow Me
- Tape measure (guides), Protractor, Dimension, Text, Axes
- Section plane, Orbit/Pan/Zoom, Walk (later)
- Architectural tools: Wall, Opening (door/window), Slab, Ceiling, Stair, Railing,
  Cabinet, Worktop, Room label
- Paint bucket (materials), Eraser, Make group/component

**Value Control Box (VCB)**: after any drag you can type a value (`2400`, `600;400`,
`30deg`, `*5`), exactly like SketchUp. Supports mm by default and `m`, `cm`.

**Groups and components**: identical semantics to SketchUp (edit in context, component
instances share a definition). Parametric objects are a special kind of component whose
definition is generated.


### 8.1 Fusion 360-inspired tooling

SketchUp gives the modelling feel; Fusion 360 has tooling that fits a dimension-driven
construction workflow better. Adopted:

- **Constraint-based 2D sketches with driving dimensions.** A sketch is a set of points,
  lines and arcs plus constraints (coincident, horizontal/vertical, parallel,
  perpendicular, equal, fixed, distance, angle, radius). A small Newton/Gauss-Newton
  solver (SolveSpace-style) keeps it consistent. This is the engine behind *Sketch mode*
  (§13.1): trace a room roughly, type the measured lengths as dimensions, and the plan
  snaps into shape. Walls, cabinet runs and stair footprints can be driven by sketch
  dimensions. Sketches live on a plane (ground, a level, or any face).
- **Sketch → feature.** Extrude a sketch profile into a parametric solid that
  regenerates when a dimension changes, instead of baking geometry at draw time. This
  is the same generator mechanism as the parametric objects (§2), so a "sketch extrude"
  is just another generator with a sketch as input. No full timeline in v1; features are
  independent objects with editable inputs.
- **Manipulator gizmo** for Move/Rotate/Scale: a triad with axis arrows, plane handles
  and rotation rings, in addition to SketchUp's inference-driven free move. Snaps to
  inference points when dragged.
- **ViewCube** in the viewport corner for standard views and orbit, plus Fusion's
  "Look At" (align view to a face).
- **Press Pull semantics** where push/pull on a face of a parametric object edits the
  parameter (wall length, cabinet width) rather than the mesh.
- **Measure and section analysis** tools with persistent results.

Interop with Fusion 360 itself: DXF for sketches both ways, OBJ/STL for meshes, and
STEP later via OpenCASCADE (import only at first) for appliances and fittings designed
in Fusion. There is no public SDK for `.f3d`, so STEP is the exchange format.

---

## 9. Parametric objects

### 9.1 Walls

- Input: centreline polyline (or left/right-justified), height (or "to level"),
  thickness, construction type from catalog (e.g. `innervegg 48x98 c/c 600, 12.5 gips
  begge sider`, `lydvegg`, `våtromsvegg c/c 400`), base level, top offset.
- Joins: automatic mitre/butt at corners and T-junctions, with priority rules. Walls
  are 2D polygons (centreline offset ± layers, joined with Clipper2) extruded to height.
- Openings subtract from the wall polygon. Each opening references the wall and a
  position along it; moving the wall carries the opening.
- Framing generator (optional detail level): bunnsvill, toppsvill, stendere at c/c,
  losholt/spikerslag around openings, kubbing, double studs at corners. Produces a
  framing mesh (for visualisation) and lumber list.
- Cladding generator: sheet layout (gips 1200×2400/2700, 900×2400; OSB; panel), seams
  staggered, lists sheets, screws (per sheet), insulation batts (e.g. 98×570 for c/c
  600), vapour barrier area.

### 9.2 Rooms

- Detect rooms as faces of the planar graph formed by wall inner faces at a given
  level (standard "polygonise" of a line arrangement). Each room gets a name, floor
  finish, ceiling height, use category (`oppholdsrom`, `soverom`, `bad`, `bod`, ...).
- Facts: net area, BRA contribution per NS 3940:2023 (BRA-i / BRA-e / BRA-b, only area
  with height ≥ 1.9 m counts, plus the 0.6 m band rule under sloped ceilings), volume,
  window glass area, door free widths, turning circle fit (1.5 m) test.

### 9.3 Openings (doors and windows)

- Catalog-driven: nominal module sizes (e.g. `M9x21`), frame, leaf, swing direction,
  threshold, sill height, glass area. Door free width computed from frame type.
- Generates frame + leaf geometry, 2D plan symbol (swing arc), and facts (free width,
  glass area, sill height, opening dimensions for escape-window rule).

### 9.4 Staircases (trapp)

- Types: straight (rett), L with landing (repos) or winders (svingt), U with landing,
  spiral (spindeltrapp), with/without risers (åpen/lukket), stringer types (vangetrapp,
  tett vange, utenpåliggende, sentralvange).
- Solver: given floor-to-floor height, footprint constraints and the active rule set,
  propose number of risers, rise, going and angle that satisfy the stair formula and
  limits. User can lock any parameter; the solver fills the rest and reports violations.
- Geometry: treads, risers, stringers (with notch/housing geometry), landings, newel
  posts, handrails (both sides), balusters at spacing that keeps gaps ≤ 100 mm,
  headroom clearance volume (rendered as a transparent box so you can see collisions
  with the floor above).
- Facts: rise, going, angle, free width, headroom, handrail height, baluster gap,
  landing size, total run.
- Cut list: stringers (length, material, notch positions), treads (count, size,
  nosing), risers, landing frame/boards, posts, rails, balusters.

### 9.5 Kitchens

- Cabinet catalog with carcass construction: generic 600-module system (base 600
  deep × 870 high + 150 plinth, wall 350 deep, tall 2100/2200), widths 150–1200,
  corner solutions, drawers, doors, open shelves, fillers, panels, plinth, cornice.
  Each cabinet type has a *parts recipe*: sides, bottom, top rails, back, shelves, doors,
  drawer boxes and fronts, with material (16/18/19 mm melamine/MDF/plywood), edge
  banding, hardware (hinges, runners, 32-mm system holes).
- Placement tool: snap along wall face, abut neighbours, align fronts, auto-filler at
  the end of a run, cabinet run as a group with its own worktop.
- Worktop generator: polygon from the run, overhang, joints at corners, cutouts for
  sink/hob (from appliance catalog), end profiles. Lists slabs and joints.
- Appliances: box-models with clearance requirements from the catalog (oven, fridge,
  dishwasher, hob with extractor height rule).
- Elevation drawings per wall run with cabinet codes and dimensions.
- Ergonomics checks (Byggforsk / NS): distance between opposing worktops, working
  triangle, 1.5 m turning circle in front of counters for *tilgjengelig boenhet*.

### 9.6 Other parametric objects (later)

Floor/ceiling slabs with layers, railings (rekkverk) as standalone objects, wardrobes
(garderobe) sharing the cabinet system, bathroom fixtures with clearance zones,
skirting/trim (listverk) along room perimeters with lengths in the cut list.

---

## 10. Rules engine (TEK17, NS 3940, ergonomics)

**Design**

- A rule is data, not code: `id`, `source` (e.g. `TEK17 §12-14 (2) b`), `appliesTo`
  (entity type + predicate, e.g. `stair where isMainStair`), `check` (expression over
  facts), `severity` (`krav` / `preakseptert ytelse` / `anbefaling`), `message` (nb/en),
  `reference` URL to DiBK.
- Rule sets are versioned bundles (`tek17-2017`, `tek17-2022-rev`, ...) so a project is
  tied to the version in force when it was designed. Project-level toggles: *tilgjengelig
  boenhet* required or not, *universell utforming* required or not, building type.
- Evaluation runs after every transaction on dirty objects; results shown as badges in
  the viewport, a Problems panel, and in the compliance report.
- Expressions: a small, safe expression language (comparisons, arithmetic, `min/max`,
  `inRange`) evaluated over the fact dictionary. No scripting language in v1.

**Initial rule catalog (values indicative, verify every one against DiBK's current text)**

| Area | Rule (source) | Indicative content |
|---|---|---|
| Stairs | TEK17 §12-14 | Even rise through the flight. Stair formula 2×opptrinn + inntrinn ≈ 620–640 mm. Angle 30–36° for main stair. Inntrinn ≥ 250 mm (main stair). Free width ≥ 0.9 m main stair (lower for secondary/internal stair; verify). Free height ≥ 2.1 m. Handrail both sides, height ≈ 0.8–0.9 m (two heights for UU). Landing per max height difference (verify 3.3 m). |
| Railings | TEK17 §12-15 | Height ≥ 0.9 m in stairs/ramps, ≥ 1.0 m at balconies, ≥ 1.2 m where fall > 10 m. Openings ≤ 0.10 m. Not climbable. |
| Rooms | TEK17 §12-7 | Room height for rom for varig opphold ≥ 2.4 m (lower accepted in some rooms/existing buildings; verify). Sufficient size and shape for intended use. |
| Doors | TEK17 §12-13 | In *tilgjengelig boenhet*: entrance/communication door free width ≥ 0.86 m, internal doors ≥ 0.76 m. Threshold ≤ 25 mm. |
| Bathroom | TEK17 §12-9 | *Tilgjengelig boenhet*: 1.5 m turning circle, free space beside WC, step-free shower. |
| Storage | TEK17 §12-10 | Internal storage ≥ 3 m² (less for small units), sportsbod ≥ 5 m² (2.5 m² small units). |
| Daylight | TEK17 §13-7 | Rom for varig opphold: glass area ≥ 10 % of room BRA (preaccepted), or daylight factor. |
| Ventilation | TEK17 §13-2 | Fresh air ≥ 1.2 m³/h per m² in use; bedroom ≥ 26 m³/h per bed; extract kitchen 36 (forced 108), bathroom 54, WC 36, laundry 36 m³/h. |
| Escape window | TEK17 §11-13 | Width ≥ 0.5 m, height ≥ 0.6 m, width + height ≥ 1.5 m, sill ≤ 1.0 m above floor. Applies to bedrooms/living rooms without alternative escape. |
| Areas | NS 3940:2023 | BRA-i/-e/-b, 1.9 m height rule, measuring conventions. |
| Kitchen ergonomics | Byggforsk / supplier norms | ≥ 1.2 m between opposing counters, worktop height, extractor height above hob, clearance in front of dishwasher/oven. |

**Process for getting the numbers right**: one task in M4 is a rule-by-rule review with
the DiBK text open, producing a `rules/tek17/*.json` set with a citation and a test
case per rule. The engine must make it trivial for a user to see *which paragraph* a
badge comes from.

---

## 11. Quantities, cut lists and nesting

- Every generator emits `Part { id, name, material, thickness, length, width, grain,
  quantity, edgeBanding, notes, parentObject }` and `Item { sku, quantity, unit }` for
  hardware and consumables.
- Aggregation: per object, per room, per project. Grouping by material and thickness.
- **1D cutting stock** (lumber, rails, skirting, worktops): first-fit-decreasing with a
  DP improvement, configurable stock lengths (2.4/3.0/3.6/4.2/4.8/5.4/6.0 m), kerf,
  waste percentage.
- **2D nesting** (sheets, cabinet panels): MaxRects/skyline heuristic with guillotine
  constraint for panel saws, kerf (3–4 mm), grain direction constraint, trim margins.
  Output: sheet layout drawings (PDF) with part labels, utilisation %.
- Export: CSV, XLSX, PDF tables with the drawing, labels per part (printable stickers).
- Cost: optional price per unit from the catalog → material cost estimate.

---

## 12. Drawings

- Plan view per level with section height, elevations per wall/cabinet run, sections
  from section planes. Hidden-line computed from the triangle mesh with a BVH.
- Dimension tool (linear, aligned, radius), auto-dimension for walls and cabinet runs,
  room labels with area, door/window tags, north arrow, scale bar.
- Sheets: title block, scale, multiple views per sheet, PDF export with true vector
  output and DXF export for other CAD tools.

---

## 13. Interoperability

| Format | Direction | Approach |
|---|---|---|
| SKP | Import, export | SketchUp C SDK (macOS, free but check licence terms; it may restrict use in competing products). Fallback: import only via DAE/OBJ |
| DXF/DWG | Import, export | Own DXF reader/writer (text format, entities LINE/LWPOLYLINE/ARC/CIRCLE/TEXT/DIMENSION/INSERT/blocks). DWG via libredwg or ODA File Converter as an optional external step |
| PDF | Export | Core Graphics |
| USDZ | Export | ModelIO / USD writer, for AR preview on iPhone |
| glTF/OBJ | Export (import later) | Own writers |
| IFC4 | Export subset | Own STEP writer for IfcWall, IfcDoor, IfcWindow, IfcStair, IfcSlab, IfcFurnishingElement, IfcSpace with quantities. Enough for architects to drop it into their BIM |
| CSV/XLSX | Export | Cut lists, BOM, room schedules |
| PDF | Import | Vector PDFs from architects/municipality parsed with Core Graphics/PDFKit into line work; raster pages treated as images |
| Images | Import | Scans and photos of hand sketches or old plans as underlays, with perspective correction and scale calibration (see §13.1) |


### 13.1 Importing from 2D sketches and drawings

Most projects start from an existing drawing: a municipal plan, an architect's DXF/PDF,
or a hand sketch with measurements on a notepad. Briscad treats all of these as
**underlays** placed on a level, and then offers increasingly automatic ways to turn
them into walls.

**Sources**

- Vector: DXF (own reader), DWG (via libredwg or the ODA converter), vector PDF
  (PDFKit page → path elements). Layers, blocks and line types are preserved so the
  user can hide irrelevant layers (furniture, text, hatching).
- Raster: PNG/JPEG/HEIC/TIFF scans, photos from the iPhone camera (Continuity Camera
  works in a native Mac app for free), scanned PDFs.

**Underlay workflow**

1. Place: drop the file on the viewport or use *Import underlay*. It lands on the
   active level's floor plane as a locked, semi-transparent reference.
2. Rectify (raster only): four-point perspective correction so a photo taken at an
   angle becomes a true plan. Optional de-skew and threshold to clean up a pencil sketch.
3. Calibrate: click two points and type the real distance (`4 500`), or for vector
   files pick the drawing unit and scale (1:100 at A3, etc.). Multiple calibrations
   average out sketch error.
4. Align: move/rotate to the project origin, lock.
5. Trace: the Wall tool and Line tool snap to underlay geometry. For vector underlays
   snapping uses the real line endpoints and intersections. For raster underlays a
   lightweight edge-detection pass (Vision framework `VNDetectContoursRequest` or a
   Canny filter in Metal Performance Shaders) produces snap candidates along dark lines.
6. Convert (vector only): select underlay lines and *Convert to walls* or *Convert to
   edges*. Parallel line pairs at a plausible wall thickness (80–300 mm) become walls
   with the detected thickness; door swing arcs become door openings; the rest becomes
   free geometry.

**Automatic wall recognition (later, M4+)**

- Vector: a graph-based pass that pairs parallel segments into wall centrelines, resolves
  junctions, detects openings from gaps and swing arcs. Deterministic, testable.
- Raster: an on-device model (Core ML) trained for floor-plan segmentation (walls,
  doors, windows, rooms) that proposes walls for the user to accept or fix. Published
  datasets (CubiCasa5K, R2V) exist for pretraining; hand sketches need a smaller
  fine-tuning set collected during the beta. Always a proposal, never silent import.

**Hand sketches with dimensions**

Craftsmen sketch a room and write measurements on it. The useful path is not pixel
accuracy but *dimension-driven drawing*: the underlay shows the intent, the user traces
with the Wall tool and types the written lengths into the VCB. A dedicated *Sketch mode*
can make this faster: walls are drawn as a closed polyline where each segment length is
typed, angles default to 90°, and the polyline closes with a reported closing error so
measuring mistakes are caught immediately.

---

## 14. Roadmap

Estimates assume one to two full-time senior developers. Each milestone ends in a demo
that a tømrer could try.

### M0 – Foundation (weeks 1–3)

- Workspace, packages, CI (GitHub Actions, macOS runner, `swift test`), lint, formatter.
- `BriscadGeometry` basics with tests: vectors, planes, polygons, triangulation.
- Metal viewport: grid, axes, orbit/pan/zoom, a hard-coded box, GPU picking.
- Document skeleton: `.briscad` package save/load, undo of a trivial property.
- Demo: open a document, orbit a box, move it, undo, save, reopen.

### M1 – Direct modelling core (months 1–4)

- Half-edge mesh with edge insertion, face detection, push/pull, move/rotate/scale.
- Inference engine, VCB, select tool, groups/components, tags, materials, paint.
- Edge rendering, styles, section planes, scenes, tape measure, dimensions in 3D.
- Demo: model a room with a window niche by hand, as you would in SketchUp.
- Exit criteria: fuzz tests green, 1M triangles at 60 fps, no known topology crashes.

### M2 – Architectural layer (months 4–7)

- Wall tool with construction catalog, joins, openings, slabs, levels.
- Room detection, room schedule, NS 3940 areas.
- Framing and cladding generators with lumber/sheet lists and 1D/2D nesting.
- Plan view, dimensions, PDF and DXF export.
- Rule engine skeleton with first rules (rooms, doors, daylight, escape windows).
- Underlay import: DXF, vector PDF and images with perspective correction and scale
  calibration; snapping to underlay lines.
- Constraint-based 2D sketch with driving dimensions (Sketch mode) and sketch extrude
  feature; manipulator gizmo and ViewCube.
- Demo: photograph a hand sketch with measurements, calibrate it, trace walls with
  typed lengths, place openings, get BRA, a stud/gips list and a dimensioned plan PDF.

### M3 – Stairs and kitchens (months 7–10)

- Stair generator for all types with solver, railings, headroom volume, cut list.
- Kitchen catalog, cabinet placement, worktops, appliances, elevations, cut list with
  sheet nesting.
- Stair and kitchen rules (TEK17 §12-14/§12-15, ergonomics).
- Demo: add a U-stair and an L-kitchen to the apartment; print cut lists and the
  stair compliance sheet.

### M4 – Compliance, reports, interop (months 10–13)

- Rule-by-rule TEK17 review with citations and tests; compliance report PDF.
- Problems panel, badges, rule set versioning, project toggles (tilgjengelig boenhet).
- SKP/USDZ/glTF/IFC-subset export, DWG import, vector-to-wall conversion, and a
  first version of automatic wall recognition on raster underlays.
- Performance pass, crash reporting, autosave/recovery, onboarding.
- Closed beta with 5–10 craftsmen; collect catalogs they actually use.

### M5 – Release (months 13–15)

- Notarisation, Sparkle updates, licensing, website, documentation in Norwegian.
- Stabilisation from beta feedback. v1.0.

Later: iPad port, cloud catalogs from suppliers, CNC export (DXF per part, Homag/Biesse
formats), photorealistic render via RealityKit or path tracer, multi-user sync.

---

## 15. Testing strategy

- **Geometry**: unit tests per operation, property-based fuzzing with invariant checks,
  golden-file tests (input ops → expected mesh hash).
- **Generators**: snapshot tests of `{mesh stats, quantities, facts}` for fixed inputs.
  Any change to output must be reviewed in the diff.
- **Rules**: one test per rule with a passing and a failing fixture, citing the clause.
- **Rendering**: offscreen Metal render to PNG, perceptual diff against baselines, run
  on a Mac runner.
- **UI**: XCUITest for the main flows (draw, push/pull, undo, save), kept small.
- **Performance**: benchmark models (small flat, large house) tracked per commit.

---

## 16. Risks and mitigations

| Risk | Mitigation |
|---|---|
| Half-edge topology robustness (the classic CAD sinkhole) | Tolerance grid, robust predicates, fuzzing from week 1, never booleans in the half-edge mesh |
| Inference feel not matching SketchUp | Build it as an isolated module with recorded-input tests; spend real time with SketchUp users in M1 |
| TEK17 numbers wrong or stale | Data-driven rules with citations, versioned rule sets, explicit review task, disclaimer that the tool assists but does not replace the ansvarlig prosjekterende |
| Scope creep (BIM, MEP, rendering) | The non-goals list in §1; every feature must serve "model → check → cut list" |
| Catalog data (cabinets, doors) is tedious | Start with one generic system; design the catalog format so suppliers' data can be added as JSON bundles |
| SketchUp SDK licence restrictions | Read the licence before M4; have DAE/OBJ fallback |
| Solo/small team burnout | Milestones end in demos; cut M3 kitchen scope to base cabinets first if needed |
| Swift C++ interop friction with Manifold/Clipper2 | Thin C shims compiled as separate targets; keep the surface area tiny |

---

## 17. Decisions still open

These do not block M0 but should be settled before M2.

1. Target customers and pricing (craftsmen vs. private renovators changes the UI depth).
2. Minimum macOS version (15 proposed).
3. Which cabinet systems to model first (generic 600-module, IKEA Metod, a Norwegian
   supplier).
4. Whether SKP import is a launch requirement (drives SDK licence review timing).
5. Whether to ship a Norwegian-only UI in v1 or both languages.
6. Rule set scope at launch: all of chapter 12 and 13, or only what §9 lists.

---

## 18. First two weeks, concretely

1. `git init`, workspace with `App` and the `Packages/*` skeleton, `swift test` running
   in CI.
2. `BriscadCore`: `Length` (mm), `Tolerance`, `EntityID`.
3. `BriscadGeometry`: `Vec3`, `Plane`, `Transform`, `Polygon2` (area, contains,
   earcut triangulation) with tests.
4. `BriscadRender`: `MTKView` in an `NSViewRepresentable`, grid and axes, camera with
   orbit/pan/zoom and a depth-tested box; ID-buffer picking returning the entity under
   the cursor.
5. `BriscadModel`: `Document`, `Entity`, `Transaction`, `ChangeLog`, JSON round-trip,
   `NSUndoManager` bridge; move the box with undo/redo.
6. Spike: insert a line into a face and watch the face split. This spike tells us how
   hard M1 will really be.
