import BriscadCore
import BriscadGeometry
import Foundation
import Testing

@Suite struct TriangulationTests {
    func triangleArea(_ v: [Vec2], _ tris: [(Int, Int, Int)]) -> Double {
        tris.reduce(0.0) { $0 + abs((v[$1.1] - v[$1.0]).cross(v[$1.2] - v[$1.0])) * 0.5 }
    }

    func check(_ poly: Polygon2, _ label: String) {
        let p = poly.normalized()
        let (v, tris) = p.triangulate()
        let expected = p.area
        let got = triangleArea(v, tris)
        #expect(abs(got - expected) < max(1, expected * 1e-6), "\(label): triangles cover \(got) of \(expected)")
        for t in tris {
            let a = (v[t.1] - v[t.0]).cross(v[t.2] - v[t.0])
            #expect(a > -1e-6, "\(label): clockwise triangle")
            // Centroid must be inside the polygon.
            let c = (v[t.0] + v[t.1] + v[t.2]) / 3
            if a > 1 { #expect(p.contains(c), "\(label): triangle centroid outside polygon") }
        }
    }

    @Test func notchedOutlineWithCollinearPoints() {
        // Wall face with two floor-level door notches: collinear points along the bottom.
        let ring: [Vec2] = [
            Vec2(0, 0), Vec2(1000, 0), Vec2(1000, 2100), Vec2(1900, 2100), Vec2(1900, 0),
            Vec2(4000, 0), Vec2(4000, 2100), Vec2(4900, 2100), Vec2(4900, 0),
            Vec2(6000, 0), Vec2(6000, 2400), Vec2(0, 2400),
        ]
        check(Polygon2(outer: ring), "two notches")
    }

    @Test func gridOfCircleHolesTangentToEachOthersExtremes() {
        // A tray panel: a 2 × 2 block of Ø75 holes 10 apart between a Ø125 and a Ø85 hole,
        // whose top and bottom points lie on the rays from the block's right-most points.
        func circle(_ c: Vec2, _ r: Double) -> [Vec2] {
            (0..<64).map { k in let a = 2 * Double.pi * Double(k) / 64; return c + Vec2(cos(a), sin(a)) * r }
        }
        let holes = [circle(Vec2(145, 110), 62.5), circle(Vec2(260, 67.5), 37.5), circle(Vec2(260, 152.5), 37.5),
                     circle(Vec2(345, 67.5), 37.5), circle(Vec2(345, 152.5), 37.5), circle(Vec2(440, 110), 42.5)]
        check(Polygon2(outer: [Vec2(20, 20), Vec2(630, 20), Vec2(630, 200), Vec2(20, 200)], holes: holes), "hole grid")
    }

    @Test func rectangleWithCircleHole() {
        let hole = OpeningShapeProbe.circle(center: Vec2(1500, 1300), rx: 500, ry: 500, n: 32)
        check(Polygon2(outer: Polygon2.rectangle(width: 3000, height: 2400).outer, holes: [hole]), "circle hole")
    }

    @Test func rectangleWithTriangleAndArchHoles() {
        let tri = [Vec2(500, 800), Vec2(1500, 800), Vec2(1000, 1800)]
        var arch = [Vec2(2000, 800), Vec2(2800, 800), Vec2(2800, 1400)]
        for i in 1..<16 { let a = Double(i) / 16 * .pi; arch.append(Vec2(2400 + cos(a) * 400, 1400 + sin(a) * 400)) }
        arch.append(Vec2(2000, 1400))
        check(Polygon2(outer: Polygon2.rectangle(width: 3000, height: 2400).outer, holes: [tri, arch]), "triangle + arch holes")
    }

    @Test func manyHolesAndNotches() {
        var ring: [Vec2] = [Vec2(0, 0)]
        for k in 0..<5 {
            let s = 800.0 + Double(k) * 2500
            ring += [Vec2(s, 0), Vec2(s, 2100), Vec2(s + 800, 2100), Vec2(s + 800, 0)]
        }
        ring += [Vec2(13300, 0), Vec2(13300, 2400), Vec2(0, 2400)]
        let holes = (0..<4).map { k -> [Vec2] in
            let s = 2000.0 + Double(k) * 2500
            return Polygon2.rectangle(origin: Vec2(s, 2150), width: 400, height: 200).outer
        }
        check(Polygon2(outer: ring, holes: holes), "five notches, four holes")
    }

    @Test func collinearRunsAreHandled() {
        // Square with extra collinear points on every edge.
        var ring: [Vec2] = []
        for i in 0..<5 { ring.append(Vec2(Double(i) * 250, 0)) }
        for i in 1..<5 { ring.append(Vec2(1000, Double(i) * 250)) }
        for i in 1..<5 { ring.append(Vec2(1000 - Double(i) * 250, 1000)) }
        for i in 1..<4 { ring.append(Vec2(0, 1000 - Double(i) * 250)) }
        check(Polygon2(outer: ring), "collinear runs")
    }
}

enum OpeningShapeProbe {
    static func circle(center: Vec2, rx: Double, ry: Double, n: Int) -> [Vec2] {
        (0..<n).map { i in
            let a = Double(i) / Double(n) * 2 * .pi
            return Vec2(center.x + cos(a) * rx, center.y + sin(a) * ry)
        }
    }
}
