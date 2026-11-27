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

    /// Connects `hole` to `ring` with a zero-width bridge, returning the merged ring.
    private static func bridge(hole: [Int], into ring: [Int], vertices v: [Vec2]) -> [Int] {
        // Right-most hole vertex M.
        let mPos = hole.indices.max { v[hole[$0]].x < v[hole[$1]].x }!
        let m = v[hole[mPos]]

        // Cast ray from M in +x; find closest edge intersection on the outer ring.
        var bestT = Double.infinity
        var bestEdge = -1
        var bestPoint = Vec2.zero
        for i in ring.indices {
            let a = v[ring[i]], b = v[ring[(i + 1) % ring.count]]
            guard (a.y <= m.y && b.y >= m.y) || (b.y <= m.y && a.y >= m.y) else { continue }
            guard abs(b.y - a.y) > 1e-12 else { continue }
            let t = (m.y - a.y) / (b.y - a.y)
            let x = a.x + t * (b.x - a.x)
            if x >= m.x - Tolerance.length, x - m.x < bestT {
                bestT = x - m.x
                bestEdge = i
                bestPoint = Vec2(x, m.y)
            }
        }
        guard bestEdge >= 0 else {
            // Degenerate input; just concatenate.
            return ring + hole
        }
        // Candidate bridge vertex: the edge endpoint with the larger x.
        let i0 = bestEdge, i1 = (bestEdge + 1) % ring.count
        var pIdx = v[ring[i0]].x > v[ring[i1]].x ? i0 : i1
        let p = v[ring[pIdx]]
        // Any reflex outer vertex inside triangle (M, bestPoint, P) is a better, closer candidate.
        var bestAngle = Double.infinity
        for i in ring.indices where i != pIdx {
            let q = v[ring[i]]
            if pointInTriangle(q, m, bestPoint, p) {
                let d = q - m
                let angle = abs(atan2(d.y, d.x))
                if angle < bestAngle {
                    bestAngle = angle
                    pIdx = i
                }
            }
        }
        // Rotate hole so it starts at M, then splice: ring[0...p], hole..., M, P, ring[p+1...]
        let rotatedHole = Array(hole[mPos...] + hole[..<mPos])
        var merged: [Int] = []
        merged.append(contentsOf: ring[...pIdx])
        merged.append(contentsOf: rotatedHole)
        merged.append(rotatedHole[0])
        merged.append(ring[pIdx])
        merged.append(contentsOf: ring[(pIdx + 1)...])
        return merged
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
                // Numerically degenerate remainder: drop the most collinear vertex and keep going.
                guardCount += 1
                if guardCount > ring.count { break }
                var worst = 0
                var worstCross = Double.infinity
                for i in ring.indices {
                    let a = v[ring[(i + ring.count - 1) % ring.count]], b = v[ring[i]], c = v[ring[(i + 1) % ring.count]]
                    let cr = abs((b - a).cross(c - b))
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
