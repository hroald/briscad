import BriscadCore
import BriscadGeometry
import Foundation
import Testing

@Suite struct PlanarGraphTests {
    @Test func squareIsOneFace() {
        let pts = [Vec2(0, 0), Vec2(10, 0), Vec2(10, 10), Vec2(0, 10)]
        let faces = PlanarGraph.polygonize(points: pts, edges: [(0, 1), (1, 2), (2, 3), (3, 0)])
        #expect(faces.count == 1)
        #expect(Tolerance.equal(faces[0].area, 100))
        #expect(faces[0].holes.isEmpty)
    }

    @Test func diagonalSplitsSquare() {
        let pts = [Vec2(0, 0), Vec2(10, 0), Vec2(10, 10), Vec2(0, 10)]
        let faces = PlanarGraph.polygonize(points: pts, edges: [(0, 1), (1, 2), (2, 3), (3, 0), (0, 2)])
        #expect(faces.count == 2)
        #expect(faces.allSatisfy { Tolerance.equal($0.area, 50) })
    }

    @Test func danglingEdgeIgnored() {
        let pts = [Vec2(0, 0), Vec2(10, 0), Vec2(10, 10), Vec2(0, 10), Vec2(5, 5), Vec2(20, 5)]
        let faces = PlanarGraph.polygonize(points: pts, edges: [(0, 1), (1, 2), (2, 3), (3, 0), (0, 4), (1, 5)])
        #expect(faces.count == 1)
        #expect(faces[0].outer.count == 4)
        #expect(Tolerance.equal(faces[0].area, 100))
    }

    @Test func innerSquareBecomesHoleAndIsland() {
        let pts = [Vec2(0, 0), Vec2(10, 0), Vec2(10, 10), Vec2(0, 10),
                   Vec2(3, 3), Vec2(6, 3), Vec2(6, 6), Vec2(3, 6)]
        let faces = PlanarGraph.polygonize(points: pts, edges: [(0, 1), (1, 2), (2, 3), (3, 0), (4, 5), (5, 6), (6, 7), (7, 4)])
        #expect(faces.count == 2)
        let outer = faces.first { $0.outer.count == 4 && $0.area > 50 }!
        #expect(outer.holes.count == 1)
        #expect(outer.holes[0].count == 4)
        let island = faces.first { $0.area < 50 }!
        #expect(Tolerance.equal(island.area, 9))
    }

    @Test func noFaceForOpenPolyline() {
        let pts = [Vec2(0, 0), Vec2(10, 0), Vec2(10, 10), Vec2(0, 10)]
        let faces = PlanarGraph.polygonize(points: pts, edges: [(0, 1), (1, 2), (2, 3)])
        #expect(faces.isEmpty)
    }
}

@Suite struct SketchMeshTests {
    func rect(_ m: inout SketchMesh, w: Double = 1000, h: Double = 500, z: Double = 0) {
        m.addPolygon([Vec3(0, 0, z), Vec3(w, 0, z), Vec3(w, h, z), Vec3(0, h, z)])
    }

    @Test func closingLoopCreatesFace() {
        var m = SketchMesh()
        m.addLine(from: Vec3(0, 0, 0), to: Vec3(1000, 0, 0))
        m.addLine(from: Vec3(1000, 0, 0), to: Vec3(1000, 500, 0))
        m.addLine(from: Vec3(1000, 500, 0), to: Vec3(0, 500, 0))
        #expect(m.faces.isEmpty)
        m.addLine(from: Vec3(0, 500, 0), to: Vec3(0, 0, 0))
        #expect(m.faces.count == 1)
        #expect(m.vertices.count == 4)
        #expect(m.edges.count == 4)
        let f = m.faces.keys.first!
        #expect(Tolerance.equal(m.area(of: f), 500_000))
        #expect(m.faces[f]!.normal.isParallel(to: .unitZ))
    }

    @Test func verticesMergeWithinTolerance() {
        var m = SketchMesh()
        m.addLine(from: Vec3(0, 0, 0), to: Vec3(100, 0, 0))
        m.addLine(from: Vec3(100.004, 0, 0), to: Vec3(100, 100, 0))
        #expect(m.vertices.count == 3)
    }

    @Test func lineAcrossFaceSplitsIt() {
        var m = SketchMesh()
        rect(&m)
        m.addLine(from: Vec3(500, 0, 0), to: Vec3(500, 500, 0))
        #expect(m.faces.count == 2)
        #expect(m.vertices.count == 6)
        #expect(m.edges.count == 7)
        for f in m.faces.keys { #expect(Tolerance.equal(m.area(of: f), 250_000)) }
    }

    @Test func diagonalSplitsFace() {
        var m = SketchMesh()
        rect(&m)
        m.addLine(from: Vec3(0, 0, 0), to: Vec3(1000, 500, 0))
        #expect(m.faces.count == 2)
        #expect(m.edges.count == 5)
    }

    @Test func crossingLinesSplitEachOther() {
        var m = SketchMesh()
        m.addLine(from: Vec3(0, 0, 0), to: Vec3(100, 0, 0))
        m.addLine(from: Vec3(50, -50, 0), to: Vec3(50, 50, 0))
        #expect(m.vertices.count == 5)
        #expect(m.edges.count == 4)
    }

    @Test func danglingLineInsideFaceKeepsFace() {
        var m = SketchMesh()
        rect(&m)
        let f = m.faces.keys.first!
        m.addLine(from: Vec3(100, 100, 0), to: Vec3(400, 300, 0))
        #expect(m.faces.count == 1)
        #expect(m.faces[f] != nil)
        #expect(m.edges.count == 5)
    }

    @Test func rectangleInsideFaceMakesHoleAndIsland() {
        var m = SketchMesh()
        rect(&m)
        let outer = m.faces.keys.first!
        m.addPolygon([Vec3(200, 100, 0), Vec3(600, 100, 0), Vec3(600, 400, 0), Vec3(200, 400, 0)])
        #expect(m.faces.count == 2)
        #expect(m.faces[outer]!.holes.count == 1)
        #expect(Tolerance.equal(m.area(of: outer), 500_000 - 120_000))
        let island = m.faces.keys.first { $0 != outer }!
        #expect(Tolerance.equal(m.area(of: island), 120_000))
        #expect(m.faces[island]!.holes.isEmpty)
    }

    @Test func pushPullLoneFaceMakesBox() {
        var m = SketchMesh()
        rect(&m)
        let f = m.faces.keys.first!
        let top = m.pushPull(f, distance: 300)
        #expect(top != nil)
        #expect(m.faces.count == 6)
        #expect(m.vertices.count == 8)
        #expect(m.edges.count == 12)
        #expect(m.bounds.max.isApproximately(Vec3(1000, 500, 300)))
        // All face normals point outward from the box centre.
        let c = Vec3(500, 250, 150)
        for (id, face) in m.faces {
            let p = m.position(face.outer[0])
            #expect(face.normal.dot(p - c) > 0, "face \(id) normal must point outward")
        }
        let tri = m.triMesh()
        #expect(tri.triangleCount == 12)
    }

    @Test func pushPullBoxTopMovesIt() {
        var m = SketchMesh()
        rect(&m)
        let top = m.pushPull(m.faces.keys.first!, distance: 300)!
        m.pushPull(top, distance: 200)
        #expect(m.faces.count == 6)
        #expect(m.vertices.count == 8)
        #expect(m.bounds.max.isApproximately(Vec3(1000, 500, 500)))
        m.pushPull(top, distance: -400)
        #expect(m.bounds.max.isApproximately(Vec3(1000, 500, 100)))
        #expect(m.faces.count == 6)
    }

    @Test func pushPullBoxSideExtendsIt() {
        var m = SketchMesh()
        rect(&m)
        m.pushPull(m.faces.keys.first!, distance: 300)
        let side = m.faces.first { $0.value.normal.isApproximately(Vec3(1, 0, 0)) }!.key
        m.pushPull(side, distance: 500)
        #expect(m.faces.count == 6)
        #expect(m.bounds.max.isApproximately(Vec3(1500, 500, 300)))
    }

    @Test func pushPullInnerRectangleMakesRecessWithHole() {
        var m = SketchMesh()
        rect(&m)
        m.pushPull(m.faces.keys.first!, distance: 300)
        let top = m.faces.first { $0.value.normal.isApproximately(.unitZ) }!.key
        m.addPolygon([Vec3(200, 100, 300), Vec3(600, 100, 300), Vec3(600, 400, 300), Vec3(200, 400, 300)])
        #expect(m.faces.count == 7)
        #expect(m.faces[top]!.holes.count == 1)
        let inner = m.faces.first { $0.key != top && $0.value.normal.isApproximately(.unitZ) }!.key
        let recessed = m.pushPull(inner, distance: -100)!
        #expect(m.faces[top]!.holes.count == 1)
        #expect(m.faces.count == 6 + 4 + 1)  // box(6, top has hole) + 4 walls + bottom of recess
        #expect(m.faces[recessed] != nil)
        #expect(Tolerance.equal(m.position(m.faces[recessed]!.outer[0]).z, 200))
        // Pocket bottom faces up (towards the opening); pocket walls face into the pocket.
        #expect(m.faces[recessed]!.normal.isApproximately(.unitZ))
        let pocketCentre = Vec3(400, 250, 250)
        for (id, face) in m.faces where face.normal.isParallel(to: .unitX) || face.normal.isParallel(to: .unitY) {
            let p = m.position(face.outer[0])
            if p.z > 200 + 1, p.z < 300 - 1 || m.faces[id]!.outer.allSatisfy({ m.position($0).z >= 199 }) {
                // Walls of the pocket are the only vertical faces whose vertices all lie in z ∈ [200, 300].
                if face.outer.allSatisfy({ let q = m.position($0); return q.z >= 199 && q.z <= 301 }) {
                    #expect(face.normal.dot(pocketCentre - p) > 0, "pocket wall \(id) must face into the pocket")
                }
            }
        }
        // Loop orientation must agree with the stored normal everywhere.
        for (id, face) in m.faces {
            let n = SketchMesh.newellNormalForTest(face.outer.map { m.position($0) })
            #expect(n.dot(face.normal) > 0.99, "face \(id) loop winding disagrees with its normal")
        }
        let tri = m.triMesh()
        #expect(tri.triangleCount > 12)
    }

    @Test func pushLoneFaceDownMakesBoxBelow() {
        var m = SketchMesh()
        rect(&m)
        m.pushPull(m.faces.keys.first!, distance: -300)
        #expect(m.faces.count == 6)
        let c = Vec3(500, 250, -150)
        for (id, face) in m.faces {
            let p = m.position(face.outer[0])
            #expect(face.normal.dot(p - c) > 0, "face \(id) normal must point outward")
            let n = SketchMesh.newellNormalForTest(face.outer.map { m.position($0) })
            #expect(n.dot(face.normal) > 0.99, "face \(id) winding")
        }
    }

    @Test func eraseEdgeRemovesFace() {
        var m = SketchMesh()
        rect(&m)
        let e = m.edges.keys.first!
        m.eraseEdge(e)
        #expect(m.faces.isEmpty)
        #expect(m.edges.count == 3)
    }

    @Test func eraseSharedEdgeMergesCoplanarFaces() {
        var m = SketchMesh()
        rect(&m)
        m.addLine(from: Vec3(500, 0, 0), to: Vec3(500, 500, 0))
        #expect(m.faces.count == 2)
        let shared = m.edge(between: m.vertex(near: Vec3(500, 0, 0))!, m.vertex(near: Vec3(500, 500, 0))!)!
        m.eraseEdge(shared)
        #expect(m.faces.count == 1)
        let f = m.faces.keys.first!
        #expect(Tolerance.equal(m.area(of: f), 500_000))
        #expect(m.faces[f]!.outer.count == 6)
    }

    @Test func verticalFaceFromLinesInSpace() {
        var m = SketchMesh()
        m.addPolygon([Vec3(0, 0, 0), Vec3(1000, 0, 0), Vec3(1000, 0, 2400), Vec3(0, 0, 2400)])
        #expect(m.faces.count == 1)
        #expect(m.faces.values.first!.normal.isParallel(to: .unitY))
    }

    @Test func pickFace() {
        var m = SketchMesh()
        rect(&m)
        let hit = m.pick(Ray(origin: Vec3(200, 200, 1000), direction: Vec3(0, 0, -1)))
        #expect(hit != nil)
        #expect(m.pick(Ray(origin: Vec3(2000, 200, 1000), direction: Vec3(0, 0, -1))) == nil)
    }

    @Test func codableRoundTrip() throws {
        var m = SketchMesh()
        rect(&m)
        m.pushPull(m.faces.keys.first!, distance: 300)
        let data = try JSONEncoder().encode(m)
        let back = try JSONDecoder().decode(SketchMesh.self, from: data)
        #expect(back == m)
        var again = back
        again.addLine(from: Vec3(0, 0, 300), to: Vec3(1000, 500, 300))
        #expect(again.faces.count == 7)
    }

    @Test func moveVertexKeepsPlanarFaces() {
        var m = SketchMesh()
        rect(&m)
        let v = m.vertex(near: Vec3(1000, 500, 0))!
        m.moveVertices([v], by: Vec3(100, 0, 0))
        #expect(m.faces.count == 1)
        m.moveVertices([v], by: Vec3(0, 0, 100))
        #expect(m.faces.count == 2)  // auto-folded into triangles
    }
}
