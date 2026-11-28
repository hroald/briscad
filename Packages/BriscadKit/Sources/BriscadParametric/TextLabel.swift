import BriscadCore
import BriscadGeometry
import Foundation

/// A text note placed in the model (local point), shown over the viewport and in plans.
public struct TextLabelSpec: Codable, Sendable, Equatable, Hashable {
    public var text: String
    public var position: Vec3
    /// Text height on paper (mm) for drawings.
    public var paperHeight: Double
    public init(text: String, position: Vec3, paperHeight: Double = 3) {
        self.text = text
        self.position = position
        self.paperHeight = paperHeight
    }
}

/// Plane-local helpers shared by the drawing tools.
public enum PolygonOffset {
    /// Offsets a closed ring (any orientation) inward by `distance` (negative: outward),
    /// mitring the corners. Works for simple polygons whose offset does not self-intersect.
    public static func offset(_ ring: [Vec2], by distance: Double) -> [Vec2] {
        let n = ring.count
        guard n >= 3 else { return ring }
        let ccw = Polygon2.signedArea(ring) > 0
        let d = ccw ? distance : -distance
        var out: [Vec2] = []
        for i in 0..<n {
            let p0 = ring[(i + n - 1) % n], p1 = ring[i], p2 = ring[(i + 1) % n]
            let e0 = (p1 - p0).normalized, e1 = (p2 - p1).normalized
            let n0 = e0.perpendicular, n1 = e1.perpendicular       // left normals: inward for CCW
            let a = p0 + n0 * d, b = p1 + n1 * d
            // Intersection of the two offset lines a + e0 s and b + e1 t.
            let den = e0.cross(e1)
            if abs(den) < 1e-9 { out.append(p1 + n1 * d); continue }
            let s = (b - a).cross(e1) / den
            out.append(a + e0 * s)
        }
        return out
    }

    /// Points on a circular arc from `a` to `b` bulging `sagitta` to the left of a→b.
    public static func arc(from a: Vec2, to b: Vec2, sagitta: Double, segments: Int = 12) -> [Vec2] {
        let chord = a.distance(to: b)
        guard chord > 1e-6, abs(sagitta) > 1e-6 else { return [a, b] }
        let r = (chord * chord / 4 + sagitta * sagitta) / (2 * abs(sagitta))
        let mid = (a + b) * 0.5
        let left = (b - a).normalized.perpendicular
        let sign: Double = sagitta > 0 ? 1 : -1
        let centre = mid - left * sign * (r - abs(sagitta))
        let a0 = atan2(a.y - centre.y, a.x - centre.x), a1 = atan2(b.y - centre.y, b.x - centre.x)
        let peak = mid + left * sagitta
        let ap = atan2(peak.y - centre.y, peak.x - centre.x)
        // Sweep from a0 to a1 through the peak.
        var sweep = a1 - a0
        func norm(_ x: Double) -> Double { var y = x; while y <= -.pi { y += 2 * .pi }; while y > .pi { y -= 2 * .pi }; return y }
        sweep = norm(sweep)
        let toPeak = norm(ap - a0)
        if (sweep > 0) != (toPeak > 0) || abs(toPeak) > abs(sweep) { sweep = sweep > 0 ? sweep - 2 * .pi : sweep + 2 * .pi }
        return (0...segments).map { k in
            let t = a0 + sweep * Double(k) / Double(segments)
            return centre + Vec2(cos(t), sin(t)) * r
        }
    }
}
