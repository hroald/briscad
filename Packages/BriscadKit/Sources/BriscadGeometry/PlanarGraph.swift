import BriscadCore
import Foundation
import simd

/// Faces of a planar straight-line graph. This is what turns "a set of coplanar edges"
/// into SketchUp-style faces: every bounded region becomes a face, dangling edges are
/// ignored, and disconnected inner components become holes.
public enum PlanarGraph {
    public struct Face: Sendable, Equatable {
        /// Counter-clockwise ring of point indices.
        public var outer: [Int]
        /// Clockwise rings.
        public var holes: [[Int]]
        public var area: Double
    }

    public static func polygonize(points: [Vec2], edges: [(Int, Int)]) -> [Face] {
        let n = points.count
        guard n >= 3, edges.count >= 3 else { return [] }

        // Half-edges: 2k is edges[k].0 -> edges[k].1, 2k+1 is the reverse.
        func origin(_ h: Int) -> Int { h & 1 == 0 ? edges[h >> 1].0 : edges[h >> 1].1 }
        func dest(_ h: Int) -> Int { h & 1 == 0 ? edges[h >> 1].1 : edges[h >> 1].0 }

        var outgoing: [[Int]] = Array(repeating: [], count: n)
        for k in edges.indices {
            outgoing[edges[k].0].append(2 * k)
            outgoing[edges[k].1].append(2 * k + 1)
        }
        func angle(_ h: Int) -> Double {
            let d = points[dest(h)] - points[origin(h)]
            return atan2(d.y, d.x)
        }
        for v in 0..<n { outgoing[v].sort { angle($0) < angle($1) } }
        var slot: [Int: Int] = [:]  // half-edge -> index in outgoing[origin]
        for v in 0..<n { for (i, h) in outgoing[v].enumerated() { slot[h] = i } }

        // Face on the left: at the destination, take the first edge clockwise from the reverse.
        func next(_ h: Int) -> Int {
            let v = dest(h)
            let r = h ^ 1
            let list = outgoing[v]
            let i = slot[r]!
            return list[(i - 1 + list.count) % list.count]
        }

        // Union-find for components.
        var parent = Array(0..<n)
        func find(_ x: Int) -> Int {
            var x = x
            while parent[x] != x { parent[x] = parent[parent[x]]; x = parent[x] }
            return x
        }
        for (a, b) in edges { parent[find(a)] = find(b) }

        var visited = Array(repeating: false, count: edges.count * 2)
        struct Loop { var ring: [Int]; var area: Double; var component: Int }
        var positive: [Loop] = []
        var negative: [Loop] = []

        for start in 0..<(edges.count * 2) where !visited[start] {
            var ring: [Int] = []
            var h = start
            repeat {
                visited[h] = true
                ring.append(origin(h))
                h = next(h)
            } while h != start && ring.count <= edges.count * 2
            let cleaned = removeSpurs(ring)
            guard cleaned.count >= 3 else { continue }
            let area = signedArea(cleaned, points)
            if area > Tolerance.lengthSquared {
                positive.append(Loop(ring: cleaned, area: area, component: find(cleaned[0])))
            } else if area < -Tolerance.lengthSquared {
                negative.append(Loop(ring: cleaned, area: area, component: find(cleaned[0])))
            }
        }

        var faces = positive.map { Face(outer: $0.ring, holes: [], area: $0.area) }
        // Each component's outer boundary becomes a hole of the smallest face of another
        // component that contains it.
        for neg in negative {
            let probe = points[neg.ring[0]]
            var best: (index: Int, area: Double)? = nil
            for (i, pos) in positive.enumerated() where pos.component != neg.component {
                if contains(pos.ring, points, probe), best == nil || pos.area < best!.area {
                    best = (i, pos.area)
                }
            }
            if let best { faces[best.index].holes.append(neg.ring) }
        }
        return faces
    }

    /// Removes back-and-forth excursions (dangling edges) from a cyclic ring.
    static func removeSpurs(_ input: [Int]) -> [Int] {
        var ring = input
        var changed = true
        while changed, ring.count >= 3 {
            changed = false
            var i = 0
            while i < ring.count, ring.count >= 3 {
                let prev = ring[(i + ring.count - 1) % ring.count]
                let nxt = ring[(i + 1) % ring.count]
                if prev == nxt {
                    // ring[i] is a spur tip; drop it and one of its duplicate neighbours.
                    let j = (i + 1) % ring.count
                    if j > i { ring.remove(at: j); ring.remove(at: i) } else { ring.remove(at: i); ring.remove(at: j) }
                    changed = true
                } else {
                    i += 1
                }
            }
        }
        // Collapse immediate duplicates.
        var out: [Int] = []
        for v in ring where out.last != v { out.append(v) }
        if out.count > 1, out.first == out.last { out.removeLast() }
        return out
    }

    static func signedArea(_ ring: [Int], _ p: [Vec2]) -> Double {
        var s = 0.0
        for i in ring.indices { s += p[ring[i]].cross(p[ring[(i + 1) % ring.count]]) }
        return s * 0.5
    }

    static func contains(_ ring: [Int], _ pts: [Vec2], _ q: Vec2) -> Bool {
        var c = false
        var j = ring.count - 1
        for i in ring.indices {
            let a = pts[ring[i]], b = pts[ring[j]]
            if (a.y > q.y) != (b.y > q.y) {
                let x = (b.x - a.x) * (q.y - a.y) / (b.y - a.y) + a.x
                if q.x < x { c.toggle() }
            }
            j = i
        }
        return c
    }
}
