import BriscadCore
import BriscadGeometry
import Foundation
import Testing

@Suite struct PolygonTests {
    @Test func rectangleArea() {
        let r = Polygon2.rectangle(width: 3000, height: 2000)
        #expect(Tolerance.equal(r.area, 6_000_000))
        #expect(Tolerance.equal(r.perimeter, 10_000))
    }

    @Test func areaWithHole() {
        var p = Polygon2.rectangle(width: 1000, height: 1000)
        p.holes = [Polygon2.rectangle(origin: Vec2(250, 250), width: 500, height: 500).outer]
        #expect(Tolerance.equal(p.normalized().area, 750_000))
    }

    @Test func containsRespectsHoles() {
        var p = Polygon2.rectangle(width: 1000, height: 1000)
        p.holes = [Polygon2.rectangle(origin: Vec2(250, 250), width: 500, height: 500).outer]
        p = p.normalized()
        #expect(p.contains(Vec2(100, 100)))
        #expect(!p.contains(Vec2(500, 500)))
        #expect(!p.contains(Vec2(2000, 100)))
    }

    @Test func triangulatesConvex() {
        let (_, tris) = Polygon2.rectangle(width: 10, height: 5).triangulate()
        #expect(tris.count == 2)
    }

    @Test func triangulatesConcaveL() {
        // L-shape
        let l = Polygon2(outer: [Vec2(0, 0), Vec2(10, 0), Vec2(10, 4), Vec2(4, 4), Vec2(4, 10), Vec2(0, 10)])
        let (v, tris) = l.triangulate()
        #expect(tris.count == l.outer.count - 2)
        let area = tris.reduce(0.0) { $0 + abs((v[$1.1] - v[$1.0]).cross(v[$1.2] - v[$1.0])) * 0.5 }
        #expect(Tolerance.equal(area, l.area))
    }

    @Test func triangulatesWithHole() {
        var p = Polygon2.rectangle(width: 1000, height: 1000)
        p.holes = [Polygon2.rectangle(origin: Vec2(250, 250), width: 500, height: 500).outer]
        let (v, tris) = p.triangulate()
        // n + 2h - 2 triangles for one hole: 8 + 2 - 2 = 8
        #expect(tris.count == 8)
        let area = tris.reduce(0.0) { $0 + abs((v[$1.1] - v[$1.0]).cross(v[$1.2] - v[$1.0])) * 0.5 }
        #expect(Tolerance.equal(area, 750_000))
        // All triangles must be CCW.
        for t in tris { #expect((v[t.1] - v[t.0]).cross(v[t.2] - v[t.0]) > 0) }
    }
}

@Suite struct TransformTests {
    @Test func translateThenRotate() {
        let t = Transform.rotation(angle: .pi / 2, axis: .unitZ) * Transform.translation(Vec3(1, 0, 0))
        let p = t.apply(toPoint: .zero)
        #expect(p.isApproximately(Vec3(0, 1, 0)))
    }

    @Test func inverseRoundTrip() {
        let t = Transform.translation(Vec3(10, 20, 30)) * Transform.rotation(angle: 0.7, axis: Vec3(1, 1, 0)) * Transform.scale(2)
        let p = Vec3(3, -4, 5)
        #expect(t.inverse.apply(toPoint: t.apply(toPoint: p)).isApproximately(p))
    }

    @Test func codableRoundTrip() throws {
        let t = Transform.translation(Vec3(1, 2, 3)) * Transform.rotation(angle: 1, axis: .unitY)
        let data = try JSONEncoder().encode(t)
        let back = try JSONDecoder().decode(Transform.self, from: data)
        #expect(back == t)
    }
}

@Suite struct MeshTests {
    @Test func boxBoundsAndRay() {
        let m = TriMesh.box(size: Vec3(100, 200, 300))
        #expect(m.triangleCount == 12)
        #expect(m.bounds.max.isApproximately(Vec3(100, 200, 300)))
        let ray = Ray(origin: Vec3(50, 100, 1000), direction: Vec3(0, 0, -1))
        let hit = try! #require(m.intersect(ray))
        #expect(Tolerance.equal(hit.t, 700))
        #expect(m.intersect(Ray(origin: Vec3(500, 100, 1000), direction: Vec3(0, 0, -1))) == nil)
    }

    @Test func boxNormalsPointOutward() {
        let m = TriMesh.box(size: Vec3(1, 1, 1))
        let c = Vec3(0.5, 0.5, 0.5)
        var i = 0
        while i + 2 < m.indices.count {
            let a = m.positions[Int(m.indices[i])], b = m.positions[Int(m.indices[i + 1])], d = m.positions[Int(m.indices[i + 2])]
            let n = (b - a).cross(d - a)
            #expect(n.dot(a - c) > 0, "winding must face outward")
            #expect(n.normalized.isApproximately(m.normals[Int(m.indices[i])]))
            i += 3
        }
    }

    @Test func extrudeMatchesBox() {
        let m = TriMesh.extrude(Polygon2.rectangle(width: 100, height: 200), on: .xy, height: 300)
        #expect(m.triangleCount == 12)
        #expect(m.bounds.max.isApproximately(Vec3(100, 200, 300)))
        let c = Vec3(50, 100, 150)
        var i = 0
        while i + 2 < m.indices.count {
            let a = m.positions[Int(m.indices[i])], b = m.positions[Int(m.indices[i + 1])], d = m.positions[Int(m.indices[i + 2])]
            #expect((b - a).cross(d - a).dot(a - c) > 0)
            i += 3
        }
    }

    @Test func featureEdgesSkipDiagonals() {
        let box = TriMesh.box(size: Vec3(1, 2, 3))
        #expect(box.featureEdges.count == 24)  // 6 faces × 4 border edges (faces don't share vertices)
        let quad = TriMesh.extrude(Polygon2.rectangle(width: 10, height: 10), on: .xy, height: 10)
        #expect(quad.featureEdges.count == 24)
    }

    @Test func bboxRay() {
        let b = BBox(min: .zero, max: Vec3(10, 10, 10))
        #expect(b.intersect(Ray(origin: Vec3(5, 5, 50), direction: Vec3(0, 0, -1))) != nil)
        #expect(b.intersect(Ray(origin: Vec3(50, 5, 50), direction: Vec3(0, 0, -1))) == nil)
        #expect(b.intersect(Ray(origin: Vec3(5, 5, 5), direction: Vec3(0, 0, -1))) == 0)
    }

    @Test func planeRay() {
        let p = Plane.xy
        let t = p.intersect(Ray(origin: Vec3(0, 0, 5), direction: Vec3(0, 0, -1)))
        #expect(t == 5)
        #expect(p.intersect(Ray(origin: Vec3(0, 0, 5), direction: Vec3(1, 0, 0))) == nil)
    }
}
