import BriscadCore
import BriscadGeometry
import Foundation
import Testing

/// Random drawing sequences must never crash, must keep invariants, and triangulation
/// must cover every face's area.
@Suite struct SketchMeshFuzzTests {
    struct LCG {
        var state: UInt64
        mutating func next() -> Double {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Double(state >> 11) / Double(1 << 53)
        }
        mutating func pick(_ n: Int) -> Int { Int(next() * Double(n)) % n }
    }

    func check(_ m: SketchMesh, _ label: String) {
        // Every loop edge exists and every face's loop is planar; triangulated area matches.
        for (id, face) in m.faces {
            for loop in face.loops {
                #expect(loop.count >= 3, "\(label) face \(id) loop too short")
                for i in loop.indices {
                    #expect(m.edge(between: loop[i], loop[(i + 1) % loop.count]) != nil, "\(label) face \(id) missing edge")
                }
            }
            let (plane, poly) = m.polygon(of: id)
            for v in face.loops.flatMap({ $0 }) { #expect(plane.contains(m.position(v)), "\(label) face \(id) not planar") }
            let (v2, tris) = poly.triangulate()
            let area = tris.reduce(0.0) { $0 + abs((v2[$1.1] - v2[$1.0]).cross(v2[$1.2] - v2[$1.0])) * 0.5 }
            #expect(abs(area - poly.area) < max(1, poly.area * 1e-6), "\(label) face \(id) triangulation area \(area) vs \(poly.area)")
        }
        for (id, e) in m.edges {
            #expect(m.vertices[e.a] != nil && m.vertices[e.b] != nil, "\(label) edge \(id) dangling vertex")
        }
    }

    @Test func randomRectanglesOnGround() {
        for seed in 1...25 {
            var rng = LCG(state: UInt64(seed) * 7919)
            var m = SketchMesh()
            for _ in 0..<8 {
                let x = Double(rng.pick(20)) * 100, y = Double(rng.pick(20)) * 100
                let w = Double(rng.pick(10) + 1) * 100, h = Double(rng.pick(10) + 1) * 100
                m.addPolygon([Vec3(x, y, 0), Vec3(x + w, y, 0), Vec3(x + w, y + h, 0), Vec3(x, y + h, 0)])
            }
            check(m, "seed \(seed)")
            // Push/pull a few faces.
            for f in m.faces.keys.sorted().prefix(3) where m.faces[f] != nil {
                m.pushPull(f, distance: Double(rng.pick(5) + 1) * 100)
            }
            check(m, "seed \(seed) after push/pull")
        }
    }

    @Test func randomLinesAndErasures() {
        for seed in 1...25 {
            var rng = LCG(state: UInt64(seed) * 104729)
            var m = SketchMesh()
            m.addPolygon([Vec3(0, 0, 0), Vec3(2000, 0, 0), Vec3(2000, 2000, 0), Vec3(0, 2000, 0)])
            for _ in 0..<12 {
                let a = Vec3(Double(rng.pick(21)) * 100, Double(rng.pick(21)) * 100, 0)
                let b = Vec3(Double(rng.pick(21)) * 100, Double(rng.pick(21)) * 100, 0)
                m.addLine(from: a, to: b)
            }
            check(m, "seed \(seed) lines")
            for _ in 0..<4 {
                let edges = m.edges.keys.sorted()
                guard !edges.isEmpty else { break }
                m.eraseEdge(edges[rng.pick(edges.count)])
            }
            check(m, "seed \(seed) after erase")
            let data = try! JSONEncoder().encode(m)
            let back = try! JSONDecoder().decode(SketchMesh.self, from: data)
            #expect(back == m)
        }
    }
}
