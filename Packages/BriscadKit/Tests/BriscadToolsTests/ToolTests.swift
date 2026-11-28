import BriscadCore
import BriscadGeometry
import BriscadModel
import BriscadRender
import BriscadTools
import Foundation
import Testing

/// Drives tools headlessly: top-down parallel camera over the ground so screen points
/// map 1:1 to world millimetres (scaled).
@MainActor
struct Harness {
    let env: ToolEnvironment
    let um = UndoManager()

    init() {
        let doc = Document()
        um.groupsByEvent = false
        doc.undoManager = um
        env = ToolEnvironment(document: doc)
        var cam = Camera()
        cam.isPerspective = false
        cam.target = Vec3(5000, 5000, 0)
        cam.pitch = .pi / 2 - 0.001
        cam.yaw = 0
        cam.distance = 20000
        cam.fovY = 2 * atan(5000.0 / 20000.0)  // visible height 10 000 mm
        env.camera = cam
        env.viewportSize = Vec2(1000, 1000)
    }

    /// Input for a ground point: project it to screen, build the ray from there.
    func input(_ x: Double, _ y: Double, z: Double = 0, mods: Modifiers = []) -> ToolInput {
        let p = Vec3(x, y, z)
        let s = env.project(p)!
        return ToolInput(screen: s, ray: env.camera.ray(at: s, viewportSize: env.viewportSize), modifiers: mods)
    }

    func click(_ x: Double, _ y: Double, z: Double = 0, mods: Modifiers = []) {
        let i = input(x, y, z: z, mods: mods)
        env.handle(.move(i))
        env.handle(.down(i))
        env.handle(.up(i))
    }

    var geometry: SketchMesh { env.model.root.geometry }
}

@Suite @MainActor struct ToolTests {
    @Test func projectionRoundTrip() {
        let h = Harness()
        let p = Vec3(1234, 5678, 0)
        let s = h.env.project(p)!
        let r = h.env.camera.ray(at: s, viewportSize: h.env.viewportSize)
        let t = Plane.xy.intersect(r)!
        #expect(r.point(at: t).isApproximately(p))
    }

    @Test func rectangleToolDrawsFace() {
        let h = Harness()
        h.env.setTool(.rectangle)
        h.click(1000, 1000)
        h.click(4000, 3000)
        #expect(h.geometry.faces.count == 1)
        #expect(Tolerance.equal(h.geometry.area(of: h.geometry.faces.keys.first!), 6_000_000))
        #expect(h.um.canUndo)
        h.um.undo()
        #expect(h.geometry.faces.isEmpty)
    }

    @Test func rectangleToolTypedSize() {
        let h = Harness()
        h.env.setTool(.rectangle)
        h.click(1000, 1000)
        h.env.handle(.move(h.input(2000, 2000)))
        h.env.handle(.typed("600;400"))
        #expect(h.geometry.faces.count == 1)
        #expect(h.geometry.bounds.max.isApproximately(Vec3(1600, 1400, 0)))
    }

    @Test func lineToolClosesLoopWithEndpointSnap() {
        let h = Harness()
        h.env.setTool(.line)
        h.click(1000, 1000)
        h.click(3000, 1000)
        h.click(3000, 2000)
        h.click(1000, 2000)
        // Slightly off the start point: endpoint inference must snap.
        h.click(1004, 1003)
        #expect(h.geometry.faces.count == 1)
        #expect(h.geometry.vertices.count == 4)
    }

    @Test func lineToolTypedLengthAlongAxis() {
        let h = Harness()
        h.env.setTool(.line)
        h.click(1000, 1000)
        h.env.handle(.move(h.input(2500, 1002)))  // near the red axis direction
        h.env.handle(.typed("2400"))
        #expect(h.geometry.edges.count == 1)
        let e = h.geometry.edges.values.first!
        let b = h.geometry.position(e.b)
        #expect(b.isApproximately(Vec3(3400, 1000, 0)))
    }

    @Test func pushPullToolExtrudes() {
        let h = Harness()
        h.env.setTool(.rectangle)
        h.click(1000, 1000)
        h.click(3000, 3000)
        h.env.setTool(.pushPull)
        let face = h.input(2000, 2000)
        h.env.handle(.move(face))
        h.env.handle(.down(face))
        h.env.handle(.typed("500"))
        #expect(h.geometry.faces.count == 6)
        #expect(h.geometry.bounds.max.isApproximately(Vec3(3000, 3000, 500)))
    }

    @Test func selectAndDeleteFace() {
        let h = Harness()
        h.env.setTool(.rectangle)
        h.click(1000, 1000)
        h.click(3000, 3000)
        h.env.setTool(.select)
        h.click(2000, 2000)
        #expect(h.env.selection.count == 1)
        if case .face = h.env.selection.first! {} else { Issue.record("expected a face selection") }
        h.env.handle(.key(.delete, []))
        #expect(h.geometry.faces.isEmpty)
        #expect(h.geometry.edges.count == 4)
    }

    @Test func moveToolMovesEdge() {
        let h = Harness()
        h.env.setTool(.rectangle)
        h.click(1000, 1000)
        h.click(3000, 3000)
        h.env.setTool(.move)
        h.click(2000, 3000)   // top edge
        h.env.handle(.move(h.input(2000, 3500)))
        h.env.handle(.typed("1000"))
        #expect(h.geometry.bounds.max.isApproximately(Vec3(3000, 4000, 0)))
        #expect(h.geometry.faces.count == 1)
    }

    @Test func eraserRemovesEdgeAndFace() {
        let h = Harness()
        h.env.setTool(.rectangle)
        h.click(1000, 1000)
        h.click(3000, 3000)
        h.env.setTool(.eraser)
        h.click(2000, 1000)
        #expect(h.geometry.edges.count == 3)
        #expect(h.geometry.faces.isEmpty)
    }
}

@Suite @MainActor struct WallToolTests {
    @Test func wallToolDrawsClosedRun() {
        let h = Harness()
        h.env.setTool(.wall)
        h.click(1000, 1000)
        h.click(5000, 1000)
        h.click(5000, 4000)
        h.click(1000, 4000)
        h.click(1002, 998)  // close on the start point via endpoint inference
        let walls = h.env.model.walls
        #expect(walls.count == 1)
        #expect(walls[0].spec.closed)
        #expect(walls[0].spec.points.count == 4)
        let rooms = h.env.model.detectRooms()
        #expect(rooms.count == 1)
        #expect(Tolerance.equal(rooms[0].area, 3900 * 2900))
    }

    @Test func wallToolTypedLengthAndEnter() {
        let h = Harness()
        h.env.setTool(.wall)
        h.click(1000, 1000)
        h.env.handle(.move(h.input(3000, 1001)))
        h.env.handle(.typed("3600"))
        h.env.handle(.key(.enter, []))
        let walls = h.env.model.walls
        #expect(walls.count == 1)
        #expect(walls[0].spec.points.last!.isApproximately(Vec2(4600, 1000)))
    }

    @Test func doorToolAddsOpening() {
        let h = Harness()
        h.env.setTool(.wall)
        h.click(1000, 1000)
        h.click(5000, 1000)
        h.env.handle(.key(.enter, []))
        h.env.setTool(.door)
        h.click(3000, 1000)
        let spec = h.env.model.walls[0].spec
        #expect(spec.openings.count == 1)
        #expect(spec.openings[0].kind == .door)
        #expect(Tolerance.equal(spec.openings[0].offset, 2000 - 450))
    }
}

@Suite @MainActor struct PaintAndTapeTests {
    @Test func tapeCreatesDimension() {
        let h = Harness()
        h.env.setTool(.rectangle)
        h.click(1000, 1000)
        h.click(3000, 2000)
        h.env.setTool(.tape)
        h.click(1000, 1000)
        h.click(3000, 1000)
        let dims = h.env.model.allEntities.compactMap { $0.content.dimension }
        #expect(dims.count == 1)
        #expect(Tolerance.equal(dims[0].length, 2000))
        #expect(!h.env.model.allEntities.first { $0.content.dimension != nil }!.localMesh()!.isEmpty)
    }

    @Test func paintSetsEntityColour() {
        let h = Harness()
        h.env.setTool(.wall)
        h.click(1000, 1000)
        h.click(5000, 1000)
        h.env.handle(.key(.enter, []))
        h.env.setTool(.paint)
        h.env.defaults.paintMaterial = nil   // paint a colour, not a material
        h.env.defaults.paintColor = SIMD4(1, 0, 0, 1)
        h.click(3000, 1000)
        let wall = h.env.model.allEntities.first { $0.content.wall != nil }!
        #expect(wall.color == SIMD4(1, 0, 0, 1))
        h.um.undo()
        #expect(h.env.model[wall.id]?.color == nil)
    }
}

@Suite @MainActor struct UnderlayTests {
    @Test func calibrateScalesUnderlayAboutFirstPoint() {
        let h = Harness()
        // A 1000 × 800 px image placed at 10 mm/px: 10 000 × 8 000 mm.
        UnderlayImport.add(imageData: Data([1, 2, 3]), name: "plan", pixelWidth: 1000, pixelHeight: 800, millimetresPerPixel: 10, to: h.env)
        let before = h.env.model.allEntities.first { $0.content.image != nil }!
        #expect(before.content.image?.width == 10_000)
        #expect(h.env.activeToolID == .calibrate)
        #expect(h.env.model.assets.count == 1)
        // The image shows a 4 000 mm wall as 2 000 mm: pick two points 2 000 apart, type 4000.
        h.click(1000, 1000)
        h.click(3000, 1000)
        h.env.handle(.typed("4000"))
        let after = h.env.model[before.id]!
        #expect(abs((after.content.image?.width ?? 0) - 20_000) < 0.01)
        #expect(abs((after.content.image?.height ?? 0) - 16_000) < 0.01)
        // The first point stays fixed: origin moved from (0,0) to 1000 - 2×1000 = -1000.
        #expect(after.transform.translation.isApproximately(Vec3(-1000, -1000, 0)))
        h.um.undo()
        #expect(h.env.model[before.id]?.content.image?.width == 10_000)
    }

    @Test func assetsRoundTripThroughTheFile() throws {
        let h = Harness()
        UnderlayImport.add(imageData: Data([9, 8, 7, 6]), name: "scan", pixelWidth: 10, pixelHeight: 10, millimetresPerPixel: 100, to: h.env)
        let wrapper = try ModelFile.write(h.env.model)
        #expect(wrapper.fileWrappers?["assets"]?.fileWrappers?.count == 1)
        let back = try ModelFile.read(wrapper)
        #expect(back.assets.values.first == Data([9, 8, 7, 6]))
        #expect(back == h.env.model)
    }
}


@Suite @MainActor struct RotateAndSelectTests {
    @Test func rotateToolTurnsEntity() {
        let h = Harness()
        h.env.setTool(.wall)
        h.click(1000, 1000)
        h.click(3000, 1000)
        h.env.handle(.key(.enter, []))
        let wall = h.env.model.allEntities.first { $0.content.wall != nil }!
        h.env.setTool(.select)
        h.env.selection = [.entity(wall.id)]
        h.env.setTool(.rotate)
        h.click(1000, 1000)                      // centre
        h.click(3000, 1000)                      // reference along +x
        h.env.handle(.typed("90"))
        let after = h.env.model[wall.id]!
        let end = h.env.model.worldTransform(of: after.id).apply(toPoint: Vec3(3000, 1000, 0))
        #expect(end.isApproximately(Vec3(1000, 3000, 0)))
    }

    @Test func duplicateAndBoxSelect() {
        let h = Harness()
        h.env.setTool(.wall)
        h.click(1000, 1000)
        h.click(3000, 1000)
        h.env.handle(.key(.enter, []))
        let wall = h.env.model.allEntities.first { $0.content.wall != nil }!
        h.env.selection = [.entity(wall.id)]
        h.env.duplicateSelection(offset: Vec3(0, 2000, 0))
        #expect(h.env.model.allEntities.filter { $0.content.wall != nil }.count == 2)
        // Window select around both walls.
        h.env.setTool(.select)
        let a = h.input(500, 500), b = h.input(3500, 3500)
        h.env.handle(.down(a))
        h.env.handle(.drag(b))
        h.env.handle(.up(b))
        #expect(h.env.selection.count == 2)
        // A smaller window catching only the first wall.
        let c = h.input(500, 500), d = h.input(3500, 1500)
        h.env.handle(.down(c))
        h.env.handle(.drag(d))
        h.env.handle(.up(d))
        #expect(h.env.selection.count == 1)
    }
}


@Suite @MainActor struct MaterialPaintTests {
    @Test func paintAppliesMaterialToTheHitPart() {
        let h = Harness()
        h.env.setTool(.wall)
        h.click(1000, 1000)
        h.click(5000, 1000)
        h.env.handle(.key(.enter, []))
        h.env.setTool(.paint)
        h.env.defaults.paintMaterial = "tiles-white"
        h.click(3000, 1000)
        let wall = h.env.model.allEntities.first { $0.content.wall != nil }!
        #expect(wall.materials.values.contains("tiles-white"))
        #expect(wall.materialID(slot: 0) == "tiles-white" || wall.materialID(slot: 1) == "tiles-white" || wall.materialID(slot: 2) == "tiles-white")
        // Undo removes it again.
        h.env.document.undoManager?.undo()
        let after = h.env.model.allEntities.first { $0.content.wall != nil }!
        #expect(after.materials.isEmpty)
    }
}

@Suite @MainActor struct SketchToolTests {
    @Test func roughRectangleBecomesExactWalls() {
        let h = Harness()
        h.env.defaults.wallType = .exterior
        h.env.setTool(.sketch)
        // Rough clicks, then exact lengths typed for the first two sides.
        h.click(1000, 1000)
        h.env.handle(.move(h.input(4900, 1040)))
        h.env.handle(.typed("4000"))
        h.env.handle(.move(h.input(5030, 3900)))
        h.env.handle(.typed("3000"))
        h.click(1050, 4020)
        h.click(1000, 1000)
        h.env.handle(.key(.enter, []))
        let sketch = h.env.model.allEntities.first { $0.content.sketch != nil }!
        let s = sketch.content.sketch!
        #expect(s.lines.count == 4)
        #expect(s.chains().first?.closed == true)
        let walls = h.env.model.children(of: sketch.id).filter { $0.content.wall != nil }
        #expect(walls.count == 1)
        let w = walls[0].content.wall!
        #expect(w.closed && w.isExterior)
        #expect(abs(w.segmentLength(0) - 4000) < 0.1)
        #expect(abs(w.segmentLength(1) - 3000) < 0.1)
        #expect(abs(w.segmentLength(2) - 4000) < 0.1)
        #expect(h.env.model.detectRooms().count == 1)
        // Change a length in the inspector: the wall follows and the room area updates.
        let l0 = s.lines[0].id
        SketchWalls.update(h.env, entity: sketch.id) { $0.setLength(l0, 6000) }
        let w2 = h.env.model.children(of: sketch.id).first { $0.content.wall != nil }!.content.wall!
        #expect(abs(w2.segmentLength(0) - 6000) < 0.1)
        #expect(abs(w2.segmentLength(2) - 6000) < 0.1)
    }

    @Test func partitionSnapsToWallsAndTakesTypedDistance() {
        let h = Harness()
        h.env.setTool(.sketch)
        h.click(0, 0); h.click(8000, 0); h.click(8000, 6000); h.click(0, 6000); h.click(0, 0)
        h.env.handle(.key(.enter, []))
        // Start a partition by clicking roughly on the bottom wall, type its distance from the corner,
        // then end it roughly on the top wall.
        h.click(3480, 30)
        h.env.handle(.typed("3500"))
        h.click(3520, 5960)
        h.env.handle(.key(.enter, []))
        let sketch = h.env.model.allEntities.first { $0.content.sketch != nil }!.content.sketch!
        #expect(sketch.lines.count == 5)
        let part = sketch.lines[4]
        let a = sketch.position(part.a), b = sketch.position(part.b)
        #expect(abs(a.x - 3500) < 0.1 && abs(a.y) < 0.1)
        #expect(abs(b.x - 3500) < 0.1 && abs(b.y - 6000) < 0.1)
        let rooms = h.env.model.detectRooms()
        #expect(rooms.count == 2)
    }
}

@Suite @MainActor struct GizmoTests {
    @Test func dragXArrowMovesAndRingRotates() {
        let h = Harness()
        let box = Entity(name: "Boks", transform: .translation(Vec3(4000, 4000, 0)), content: .box(size: Vec3(1000, 1000, 1000)))
        h.env.document.perform("Box") { tx in tx.insert(box) }
        h.env.selection = [.entity(box.id)]
        h.env.setTool(.select)
        // Gizmo centre: bottom middle of the box (4500, 4500, 0); 90 px ≈ 900 mm here.
        let onArrow = h.input(4500 + 600, 4500)
        h.env.handle(.down(onArrow))
        #expect(h.env.toolCapturesDrag)
        h.env.handle(.drag(h.input(4500 + 600 + 1500, 4500)))
        h.env.handle(.up(h.input(4500 + 600 + 1500, 4500)))
        #expect(!h.env.toolCapturesDrag)
        let moved = h.env.model[box.id]!.transform.apply(toPoint: .zero)
        #expect(abs(moved.x - 5500) < 1 && abs(moved.y - 4000) < 1)
        // Ring (radius 0.75 × 900): grab it on the +x side, drag a quarter turn to +y.
        let c = Vec3(6000, 4500, 0)
        let r = 0.75 * h.env.worldPerPixel(at: c) * 90
        h.env.handle(.down(h.input(c.x + r * cos(0.3), c.y + r * sin(0.3))))
        h.env.handle(.drag(h.input(c.x + r * cos(0.3 + .pi / 2), c.y + r * sin(0.3 + .pi / 2))))
        h.env.handle(.up(h.input(c.x + r * cos(0.3 + .pi / 2), c.y + r * sin(0.3 + .pi / 2))))
        let xAxis = h.env.model[box.id]!.transform.apply(toVector: Vec3(1, 0, 0))
        #expect(abs(xAxis.y - 1) < 0.01)
    }
}

@Suite @MainActor struct DrawingToolTests {
    @Test func circlePolygonAndArcAddEdges() {
        let h = Harness()
        h.env.setTool(.circle)
        h.click(5000, 5000); h.env.handle(.typed("1000"))
        #expect(h.geometry.faces.count == 1)
        #expect(h.geometry.edges.count == 24)
        h.env.setTool(.polygon)
        h.env.handle(.typed("6s"))
        h.click(8000, 5000); h.env.handle(.typed("500"))
        #expect(h.geometry.faces.count == 2)
        let before = h.geometry.edges.count
        h.env.setTool(.arc)
        h.click(1000, 1000); h.click(3000, 1000)
        h.env.handle(.move(h.input(2000, 1500))); h.env.handle(.typed("500"))
        #expect(h.geometry.edges.count - before == 16)
    }

    @Test func offsetDrawsAnInnerOutline() {
        let h = Harness()
        h.env.setTool(.rectangle)
        h.click(2000, 2000); h.env.handle(.move(h.input(6000, 5000))); h.env.handle(.typed("4000;3000"))
        #expect(h.geometry.faces.count == 1)
        h.env.setTool(.offset)
        h.click(4000, 3500)                         // pick the face
        h.env.handle(.move(h.input(4000, 2600)))    // inside
        h.env.handle(.typed("500"))
        #expect(h.geometry.faces.count == 2)
        let areas = h.geometry.faces.keys.map { h.geometry.area(of: $0) }.sorted()
        #expect(areas.count == 2 && abs(areas[0] - 3000 * 2000) < 1)
    }

    @Test func followMeSweepsAProfile() {
        let quads = FollowMe.sweep(profile: [Vec3(0, -50, 0), Vec3(0, 50, 0), Vec3(0, 50, 100), Vec3(0, -50, 100)],
                                   along: [Vec3(0, 0, 0), Vec3(2000, 0, 0), Vec3(2000, 1000, 0)], closed: false)
        #expect(quads.count == 4 * 2 + 1)
        // The mitre at the corner: the ring there lies in the 45° plane.
        // The corner ring lies on the 45° mitre plane through (2000, 0): x − 2000 = −y.
        for p in quads[0][2...3] { #expect(abs((p.x - 2000) + p.y) < 0.01) }
    }

    @Test func snapsToIntersectionsAndGuides() {
        let h = Harness()
        // A guide crossing a drawn line (edges in the mesh split each other, so the
        // intersection inference matters for guides and line work in other contexts).
        h.env.setTool(.line)
        h.click(1000, 1000); h.click(3000, 3000); h.env.handle(.key(.escape, []))
        h.env.document.perform("Guide") { tx in tx.modifySettings { $0.guides.append(Guide(point: Vec3(0, 2500, 0), direction: Vec3(1, 0, 0))) } }
        let s = Inference.snap(h.input(2510, 2495), in: h.env)
        #expect(s.kind == .intersection)
        #expect(s.point.distance(to: Vec3(2500, 2500, 0)) < 1)
        h.env.document.perform("Guide") { tx in tx.modifySettings { $0.guides.append(Guide(point: Vec3(0, 6000, 0), direction: Vec3(1, 0, 0))) } }
        let g = Inference.snap(h.input(7000, 6010), in: h.env)
        #expect(g.kind == .onGuide)
    }
}
