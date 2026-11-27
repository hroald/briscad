import BriscadCore
import Foundation
import simd

/// A planar polygon with optional holes. Outer ring is expected counter-clockwise,
/// holes clockwise; `normalized()` enforces that.
public struct Polygon2: Sendable, Equatable, Codable {
    public var outer: [Vec2]
    public var holes: [[Vec2]]

    public init(outer: [Vec2], holes: [[Vec2]] = []) {
        self.outer = outer
        self.holes = holes
    }

    public static func rectangle(origin: Vec2 = .zero, width: Double, height: Double) -> Polygon2 {
        Polygon2(outer: [
            origin,
            origin + Vec2(width, 0),
            origin + Vec2(width, height),
            origin + Vec2(0, height),
        ])
    }

    /// Shoelace formula. Positive for counter-clockwise rings.
    public static func signedArea(_ ring: [Vec2]) -> Double {
        guard ring.count >= 3 else { return 0 }
        var sum = 0.0
        for i in ring.indices {
            let a = ring[i], b = ring[(i + 1) % ring.count]
            sum += a.cross(b)
        }
        return sum * 0.5
    }

    /// Area of the outer ring minus the holes.
    public var area: Double {
        abs(Polygon2.signedArea(outer)) - holes.reduce(0) { $0 + abs(Polygon2.signedArea($1)) }
    }

    public var perimeter: Double {
        func ringLength(_ r: [Vec2]) -> Double {
            guard r.count > 1 else { return 0 }
            return r.indices.reduce(0) { $0 + r[$1].distance(to: r[($1 + 1) % r.count]) }
        }
        return ringLength(outer)
    }

    public var bounds: (min: Vec2, max: Vec2) {
        var lo = Vec2(repeating: .infinity), hi = Vec2(repeating: -.infinity)
        for p in outer { lo = simd_min(lo, p); hi = simd_max(hi, p) }
        return (lo, hi)
    }

    /// Outer ring counter-clockwise, holes clockwise, consecutive duplicates removed.
    public func normalized() -> Polygon2 {
        func dedupe(_ r: [Vec2]) -> [Vec2] {
            var out: [Vec2] = []
            for p in r where out.last.map({ !$0.isApproximately(p) }) ?? true { out.append(p) }
            if out.count > 1, out.first!.isApproximately(out.last!) { out.removeLast() }
            return out
        }
        var o = dedupe(outer)
        if Polygon2.signedArea(o) < 0 { o.reverse() }
        let h = holes.map { ring -> [Vec2] in
            var r = dedupe(ring)
            if Polygon2.signedArea(r) > 0 { r.reverse() }
            return r
        }
        return Polygon2(outer: o, holes: h)
    }

    /// Even-odd point-in-polygon test, respecting holes.
    public func contains(_ p: Vec2) -> Bool {
        func inside(_ ring: [Vec2]) -> Bool {
            var c = false
            var j = ring.count - 1
            for i in ring.indices {
                let a = ring[i], b = ring[j]
                if (a.y > p.y) != (b.y > p.y) {
                    let x = (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x
                    if p.x < x { c.toggle() }
                }
                j = i
            }
            return c
        }
        guard inside(outer) else { return false }
        return !holes.contains { inside($0) }
    }

    /// Distance from a point to the nearest boundary edge (outer or hole).
    public func distanceToBoundary(_ p: Vec2) -> Double {
        var best = Double.infinity
        for ring in [outer] + holes {
            for i in ring.indices {
                let a = ring[i], b = ring[(i + 1) % ring.count]
                let s = Segment(Vec3(a.x, a.y, 0), Vec3(b.x, b.y, 0))
                best = min(best, s.distance(to: Vec3(p.x, p.y, 0)))
            }
        }
        return best
    }

    /// Whether a circle of the given diameter fits somewhere inside (sampled on a grid).
    public func fitsCircle(diameter: Double, step: Double = 50) -> Bool {
        let r = diameter / 2
        let (lo, hi) = bounds
        var y = lo.y + r
        while y <= hi.y - r {
            var x = lo.x + r
            while x <= hi.x - r {
                let p = Vec2(x, y)
                if contains(p), distanceToBoundary(p) >= r - Tolerance.length { return true }
                x += step
            }
            y += step
        }
        return false
    }

    /// Triangulates into index triples over `vertices` (outer ring followed by each hole, in order).
    public func triangulate() -> (vertices: [Vec2], triangles: [(Int, Int, Int)]) {
        EarClipper.triangulate(self.normalized())
    }

    /// The part of `subject` inside this polygon, which must be convex (Sutherland–Hodgman).
    /// Works on the outer rings only.
    public func clip(_ subject: [Vec2]) -> [Vec2] {
        var ring = Polygon2.signedArea(outer) < 0 ? Array(outer.reversed()) : outer
        if ring.count > 1, ring.first!.isApproximately(ring.last!) { ring.removeLast() }
        var out = subject
        for i in 0..<ring.count {
            guard !out.isEmpty else { break }
            let a = ring[i], e = ring[(i + 1) % ring.count] - a
            func inside(_ p: Vec2) -> Bool { e.cross(p - a) >= -1e-9 }
            let input = out
            out = []
            for j in 0..<input.count {
                let p = input[j], q = input[(j + 1) % input.count]
                if inside(p) { out.append(p) }
                if inside(p) != inside(q) {
                    let d = q - p
                    let denom = e.cross(d)
                    if abs(denom) > 1e-12 { out.append(p + d * (e.cross(a - p) / denom)) }
                }
            }
        }
        return out
    }
}
