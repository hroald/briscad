import BriscadCore
import Foundation
import simd

/// Ear-clipping triangulation with hole bridging (Eberly's method).
/// O(n²), which is fine for the face sizes an interior model produces.
/// Input must be normalized: outer CCW, holes CW, no duplicate consecutive points.
enum EarClipper {
    static func triangulate(_ polygon: Polygon2) -> (vertices: [Vec2], triangles: [(Int, Int, Int)]) {
        var vertices = polygon.outer
        // Indices into `vertices` forming one simple ring after bridging the holes in.
        var ring = Array(vertices.indices)
        var holeRings: [[Int]] = []
        for hole in polygon.holes {
            let start = vertices.count
            vertices.append(contentsOf: hole)
            holeRings.append(Array(start..<vertices.count))
        }
        // Bridge holes starting with the one that has the right-most vertex.
        holeRings.sort { maxX($0, vertices) > maxX($1, vertices) }
        for hole in holeRings {
            ring = bridge(hole: hole, into: ring, vertices: vertices)
        }
        return (vertices, clip(ring: ring, vertices: vertices))
    }

    private static func maxX(_ ring: [Int], _ v: [Vec2]) -> Double {
        ring.map { v[$0].x }.max() ?? -.infinity
    }

    /// Connects `hole` to `ring` with a zero-width bridge, returning the merged ring
    /// (Eberly, "Triangulation by Ear Clipping", section 5).
    private static func bridge(hole: [Int], into ring: [Int], vertices v: [Vec2]) -> [Int] {
        // Right-most hole vertex M (lowest y among ties, for determinism).
        let mPos = hole.indices.max { (i, j) in
            let a = v[hole[i]], b = v[hole[j]]
            return a.x < b.x || (a.x == b.x && a.y > b.y)
        }!
        let m = v[hole[mPos]]
        let rotatedHole = Array(hole[mPos...] + hole[..<mPos])
        func splice(_ pIdx: Int) -> [Int] {
            // ring[0...P], M, hole..., M, P, ring[P+1...]
            var merged: [Int] = []
            merged.append(contentsOf: ring[...pIdx])
            merged.append(contentsOf: rotatedHole)
            merged.append(rotatedHole[0])
            merged.append(ring[pIdx])
            merged.append(contentsOf: ring[(pIdx + 1)...])
            return merged
        }

        // Nearest ring vertex M can see: the bridge crosses no ring edge and leaves the vertex
        // inside its corner. Robust where Eberly's ray grazes vertices that bridging has
        // already doubled (holes in a grid, tangent to one another's extremes).
        // Only vertices to the right of M: holes are merged right-most first, so no unmerged
        // hole reaches past M's x and the bridge cannot cut through one.
        let order = ring.indices.filter { v[ring[$0]].x >= m.x - Tolerance.length }
            .sorted { v[ring[$0]].distance(to: m) < v[ring[$1]].distance(to: m) }
        for i in order {
            let q = v[ring[i]]
            guard inCone(ring, i, m, v) else { continue }
            var blocked = false
            for k in ring.indices {
                let a = v[ring[k]], b = v[ring[(k + 1) % ring.count]]
                if a.isApproximately(q) || b.isApproximately(q) { continue }
                if segmentsCross(m, q, a, b) { blocked = true; break }
            }
            if !blocked { return splice(i) }
        }

        // Fallback, Eberly: closest intersection of the ray from M towards +x with the ring's edges.
        var bestT = Double.infinity
        var bestEdge = -1
        var bestPoint = Vec2.zero
        for i in ring.indices {
            let a = v[ring[i]], b = v[ring[(i + 1) % ring.count]]
            // Edge must straddle the ray's y (half-open to count shared vertices once).
            guard (a.y <= m.y && b.y > m.y) || (b.y <= m.y && a.y > m.y) else { continue }
            let t = (m.y - a.y) / (b.y - a.y)
            let x = a.x + t * (b.x - a.x)
            guard x >= m.x - Tolerance.length else { continue }
            let dist = x - m.x
            if dist < bestT {
                bestT = dist
                bestEdge = i
                bestPoint = Vec2(x, m.y)
            }
        }
        guard bestEdge >= 0 else { return ring + hole }

        // Visible candidate P: the intersection itself if it is a vertex, else the edge
        // endpoint with the larger x.
        let i0 = bestEdge, i1 = (bestEdge + 1) % ring.count
        var pIdx: Int
        if v[ring[i0]].isApproximately(bestPoint) {
            pIdx = i0
        } else if v[ring[i1]].isApproximately(bestPoint) {
            pIdx = i1
        } else {
            pIdx = v[ring[i0]].x > v[ring[i1]].x ? i0 : i1
            // Any ring vertex strictly inside triangle (M, I, P) blocks the view; among
            // those take the one with the smallest angle to the ray (closest to M).
            let p = v[ring[pIdx]]
            var bestAngle = Double.infinity
            for i in ring.indices where i != pIdx {
                let q = v[ring[i]]
                guard q.x >= m.x, q.x <= max(p.x, bestPoint.x) + Tolerance.length else { continue }
                guard strictlyInTriangle(q, m, bestPoint, p) else { continue }
                let d = q - m
                let angle = abs(atan2(d.y, d.x))
                let dist = d.length
                if angle < bestAngle - 1e-12 || (abs(angle - bestAngle) <= 1e-12 && dist < v[ring[pIdx]].distance(to: m)) {
                    bestAngle = angle
                    pIdx = i
                }
            }
        }
        return splice(pIdx)
    }

    /// Whether the segment from ring vertex `i` towards `p` starts into the polygon's interior
    /// (the ring runs counter-clockwise, interior on the left).
    private static func inCone(_ ring: [Int], _ i: Int, _ p: Vec2, _ v: [Vec2]) -> Bool {
        let a0 = v[ring[(i + ring.count - 1) % ring.count]], b = v[ring[i]], a1 = v[ring[(i + 1) % ring.count]]
        func cross(_ o: Vec2, _ x: Vec2, _ y: Vec2) -> Double { (x - o).cross(y - o) }
        if cross(a0, b, a1) >= 0 {
            // Convex corner: p left of a0→b and left of b→a1.
            return cross(a0, b, p) > 1e-9 && cross(b, a1, p) > 1e-9
        }
        // Reflex corner: anywhere but the outside wedge.
        return !(cross(b, a1, p) <= 1e-9 && cross(a0, b, p) <= 1e-9)
    }

    /// Proper crossing of segments pq and ab (touching or collinear overlap counts as crossing
    /// when an endpoint lies on the other segment's interior).
    private static func segmentsCross(_ p: Vec2, _ q: Vec2, _ a: Vec2, _ b: Vec2) -> Bool {
        let d1 = (q - p).cross(a - p), d2 = (q - p).cross(b - p)
        let d3 = (b - a).cross(p - a), d4 = (b - a).cross(q - a)
        let e = 1e-9
        if ((d1 > e && d2 < -e) || (d1 < -e && d2 > e)) && ((d3 > e && d4 < -e) || (d3 < -e && d4 > e)) { return true }
        func onSeg(_ x: Vec2, _ s0: Vec2, _ s1: Vec2, _ d: Double) -> Bool {
            abs(d) <= e && x.x >= min(s0.x, s1.x) - e && x.x <= max(s0.x, s1.x) + e && x.y >= min(s0.y, s1.y) - e && x.y <= max(s0.y, s1.y) + e
        }
        return onSeg(a, p, q, d1) || onSeg(b, p, q, d2)
    }

    private static func strictlyInTriangle(_ p: Vec2, _ a: Vec2, _ b: Vec2, _ c: Vec2) -> Bool {
        let d1 = (b - a).cross(p - a)
        let d2 = (c - b).cross(p - b)
        let d3 = (a - c).cross(p - c)
        let eps = 1e-9
        return (d1 > eps && d2 > eps && d3 > eps) || (d1 < -eps && d2 < -eps && d3 < -eps)
    }

    private static func clip(ring input: [Int], vertices v: [Vec2]) -> [(Int, Int, Int)] {
        var ring = input
        var triangles: [(Int, Int, Int)] = []
        triangles.reserveCapacity(max(0, ring.count - 2))
        var guardCount = 0
        while ring.count > 3 {
            var clipped = false
            for i in ring.indices {
                let prev = ring[(i + ring.count - 1) % ring.count]
                let cur = ring[i]
                let next = ring[(i + 1) % ring.count]
                let a = v[prev], b = v[cur], c = v[next]
                guard (b - a).cross(c - b) > 1e-9 else { continue }  // must be convex
                var isEar = true
                for j in ring.indices where ring[j] != prev && ring[j] != cur && ring[j] != next {
                    let q = v[ring[j]]
                    if q.isApproximately(a) || q.isApproximately(b) || q.isApproximately(c) { continue }
                    if pointInTriangle(q, a, b, c) { isEar = false; break }
                }
                if isEar {
                    triangles.append((prev, cur, next))
                    ring.remove(at: i)
                    clipped = true
                    break
                }
            }
            if !clipped {
                // No ear: remove a vertex that lies on the line through its neighbours (does
                // not change the shape), or as a last resort the most collinear one.
                guardCount += 1
                if guardCount > ring.count * 2 { break }
                var worst = 0
                var worstCross = Double.infinity
                for i in ring.indices {
                    let a = v[ring[(i + ring.count - 1) % ring.count]], b = v[ring[i]], c = v[ring[(i + 1) % ring.count]]
                    let cr = abs((b - a).cross(c - b)) / max(1e-9, (b - a).length * (c - b).length)
                    if cr < worstCross { worstCross = cr; worst = i }
                }
                ring.remove(at: worst)
            }
        }
        if ring.count == 3 { triangles.append((ring[0], ring[1], ring[2])) }
        return triangles
    }

    private static func pointInTriangle(_ p: Vec2, _ a: Vec2, _ b: Vec2, _ c: Vec2) -> Bool {
        let d1 = (b - a).cross(p - a)
        let d2 = (c - b).cross(p - b)
        let d3 = (a - c).cross(p - c)
        let hasNeg = d1 < -1e-9 || d2 < -1e-9 || d3 < -1e-9
        let hasPos = d1 > 1e-9 || d2 > 1e-9 || d3 > 1e-9
        return !(hasNeg && hasPos)
    }
}
