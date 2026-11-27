import BriscadCore
import BriscadGeometry
import Foundation
import simd

/// Builds geometry and derived data for a `WallSpec`.
public enum WallGenerator {
    public struct Output: Sendable {
        public var mesh: TriMesh
        /// Left and right face polylines (local 2D), mitred at corners.
        public var left: [Vec2]
        public var right: [Vec2]
        /// Footprint rings: outer ring first, holes after (closed walls have a hole).
        public var footprint: Polygon2
        /// Points worth snapping to: all corners top and bottom, centreline points.
        public var snapPoints: [Vec3]
        /// 2D segments of the wall faces and end caps, for room detection.
        public var faceSegments: [(Vec2, Vec2)]
    }

    public static func generate(_ spec: WallSpec) -> Output {
        guard spec.isValid else {
            return Output(mesh: TriMesh(), left: [], right: [], footprint: Polygon2(outer: []), snapPoints: [], faceSegments: [])
        }
        let (left, right) = offsetLines(spec)
        let z0 = spec.baseZ, z1 = spec.baseZ + spec.height
        var mesh = TriMesh()
        var faceSegments: [(Vec2, Vec2)] = []

        func lift(_ p: Vec2, _ z: Double) -> Vec3 { Vec3(p.x, p.y, z) }

        // Side faces per segment, with openings as holes.
        for i in 0..<spec.segmentCount {
            let (ca, cb) = spec.segment(i)
            let d = (cb - ca)
            let len = d.length
            guard len > Tolerance.length else { continue }
            let dir = d / len
            let n = dir.perpendicular  // left normal
            let (oL, oR) = spec.faceOffsets
            let openings = spec.openings.filter { $0.segment == i }

            // Opening rectangles in 3D on both faces, plus reveals. Openings that reach
            // the floor become notches in the face outline instead of holes.
            struct Cut { var l: [Vec3]; var r: [Vec3]; var s0: Double; var s1: Double; var floor: Bool }
            var cuts: [Cut] = []
            for o in openings {
                let margin = 1.0
                let w = min(o.width, len - 2 * margin)
                guard w > 10 else { continue }
                let s0 = min(max(o.offset, margin), len - margin - w)
                let s1 = s0 + w
                let floor = o.sill <= Tolerance.length
                let zb = floor ? z0 : z0 + o.sill
                let zt = min(z1 - 1, z0 + o.sill + o.height)
                guard zt - zb > 10 else { continue }
                let c0 = ca + dir * s0, c1 = ca + dir * s1
                let l0 = c0 + n * oL, l1 = c1 + n * oL
                let r0 = c0 + n * oR, r1 = c1 + n * oR
                let cut = Cut(l: [lift(l0, zb), lift(l1, zb), lift(l1, zt), lift(l0, zt)],
                              r: [lift(r0, zb), lift(r1, zb), lift(r1, zt), lift(r0, zt)], s0: s0, s1: s1, floor: floor)
                cuts.append(cut)
                // Reveals: sill (up, unless at floor level), head (down), jambs (facing into the opening).
                if !floor { addQuad(&mesh, [cut.l[0], cut.r[0], cut.r[1], cut.l[1]], normal: .unitZ) }
                addQuad(&mesh, [cut.l[3], cut.l[2], cut.r[2], cut.r[3]], normal: -.unitZ)
                let jambN = Vec3(dir.x, dir.y, 0)
                addQuad(&mesh, [cut.l[0], cut.l[3], cut.r[3], cut.r[0]], normal: jambN)
                addQuad(&mesh, [cut.r[1], cut.r[2], cut.l[2], cut.l[1]], normal: -jambN)
            }
            cuts.sort { $0.s0 < $1.s0 }

            let leftNormal = Vec3(n.x, n.y, 0)
            let L0 = left[i], L1 = left[(i + 1) % left.count]
            let R0 = right[i], R1 = right[(i + 1) % right.count]
            // Face outline along the bottom, with floor-level openings notched out.
            func outline(_ start: Vec2, _ end: Vec2, corners: (Cut) -> [Vec3]) -> [Vec3] {
                var ring: [Vec3] = [lift(start, z0)]
                for c in cuts where c.floor {
                    let q = corners(c)
                    ring += [q[0], q[3], q[2], q[1]]
                }
                ring += [lift(end, z0), lift(end, z1), lift(start, z1)]
                return ring
            }
            let leftOutline = outline(L0, L1) { $0.l }
            let rightOutline = outline(R1, R0) { c in [c.r[1], c.r[0], c.r[3], c.r[2]] }
            addFace(&mesh, outer: leftOutline, holes: cuts.filter { !$0.floor }.map(\.l), normal: leftNormal)
            addFace(&mesh, outer: rightOutline, holes: cuts.filter { !$0.floor }.map(\.r), normal: -leftNormal)
            faceSegments.append((L0, L1))
            faceSegments.append((R0, R1))
        }

        // End caps for open walls.
        if !spec.closed, let lf = left.first, let rf = right.first, let ll = left.last, let rl = right.last {
            let (a0, b0) = spec.segment(0)
            let d0 = (b0 - a0).normalized
            addQuad(&mesh, [lift(rf, z0), lift(lf, z0), lift(lf, z1), lift(rf, z1)], normal: Vec3(-d0.x, -d0.y, 0))
            let (a1, b1) = spec.segment(spec.segmentCount - 1)
            let d1 = (b1 - a1).normalized
            addQuad(&mesh, [lift(ll, z0), lift(rl, z0), lift(rl, z1), lift(ll, z1)], normal: Vec3(d1.x, d1.y, 0))
            faceSegments.append((lf, rf))
            faceSegments.append((ll, rl))
        }

        // Top and bottom.
        let footprint = footprintPolygon(left: left, right: right, closed: spec.closed)
        mesh.addFace(footprint, on: Plane(origin: Vec3(0, 0, z1), normal: .unitZ))
        mesh.addFace(footprint, on: Plane(origin: Vec3(0, 0, z0), normal: .unitZ), flip: true)

        var snaps: [Vec3] = []
        for p in left + right { snaps.append(lift(p, z0)); snaps.append(lift(p, z1)) }
        for p in spec.points { snaps.append(lift(p, z0)) }
        return Output(mesh: mesh, left: left, right: right, footprint: footprint, snapPoints: snaps, faceSegments: faceSegments)
    }

    /// Left and right offset polylines with mitred corners.
    public static func offsetLines(_ spec: WallSpec) -> (left: [Vec2], right: [Vec2]) {
        let pts = spec.points
        let n = pts.count
        let segs = spec.segmentCount
        guard segs >= 1 else { return ([], []) }
        let (oL, oR) = spec.faceOffsets
        func dirOf(_ i: Int) -> Vec2 {
            let (a, b) = spec.segment(i)
            let d = b - a
            return d.length > 0 ? d / d.length : Vec2(1, 0)
        }
        func offsetPoint(at v: Int, offset: Double) -> Vec2 {
            // Segments meeting at vertex v: incoming i-1 and outgoing i.
            let hasIn = spec.closed || v > 0
            let hasOut = spec.closed || v < n - 1
            let inIdx = (v - 1 + segs) % segs
            let outIdx = v % segs
            if hasIn, hasOut {
                let d1 = dirOf(inIdx), d2 = dirOf(outIdx)
                let n1 = d1.perpendicular, n2 = d2.perpendicular
                let p = pts[v]
                let cross = d1.cross(d2)
                if abs(cross) < 1e-9 {
                    return p + n1 * offset
                }
                // Intersection of the two offset lines.
                let a = p + n1 * offset, b = p + n2 * offset
                // Solve a + d1*t = b + d2*u
                let t = (b - a).cross(d2) / cross
                let m = a + d1 * t
                // Limit the mitre length for very sharp angles.
                let limit = abs(offset) * 4 + spec.thickness
                if m.distance(to: p) > limit { return p + ((n1 + n2).normalized) * offset }
                return m
            } else if hasOut {
                return pts[v] + dirOf(outIdx).perpendicular * offset
            } else {
                return pts[v] + dirOf(inIdx).perpendicular * offset
            }
        }
        let count = spec.closed ? n : n
        var left: [Vec2] = [], right: [Vec2] = []
        for v in 0..<count {
            left.append(offsetPoint(at: v, offset: oL))
            right.append(offsetPoint(at: v, offset: oR))
        }
        return (left, right)
    }

    static func footprintPolygon(left: [Vec2], right: [Vec2], closed: Bool) -> Polygon2 {
        if closed {
            let aL = Polygon2.signedArea(left), aR = Polygon2.signedArea(right)
            let (outer, inner) = abs(aL) >= abs(aR) ? (left, right) : (right, left)
            return Polygon2(outer: outer, holes: [inner]).normalized()
        }
        return Polygon2(outer: left + right.reversed()).normalized()
    }

    private static func addQuad(_ mesh: inout TriMesh, _ pts: [Vec3], normal: Vec3) {
        addFace(&mesh, outer: pts, holes: [], normal: normal)
    }

    private static func addFace(_ mesh: inout TriMesh, outer: [Vec3], holes: [[Vec3]], normal: Vec3) {
        let plane = Plane(origin: outer[0], normal: normal)
        let poly = Polygon2(outer: outer.map { plane.to2D($0) }, holes: holes.map { $0.map { plane.to2D($0) } })
        mesh.addFace(poly.normalized(), on: plane)
    }

    /// Nearest segment and distance along it for a local point. Returns nil for empty walls.
    public static func locate(_ p: Vec2, on spec: WallSpec) -> (segment: Int, distance: Double, perpendicular: Double)? {
        var best: (Int, Double, Double, Double)? = nil  // seg, s, perp, dist
        for i in 0..<spec.segmentCount {
            let (a, b) = spec.segment(i)
            let seg = Segment(Vec3(a.x, a.y, 0), Vec3(b.x, b.y, 0))
            let (q, t) = seg.closestPoint(to: Vec3(p.x, p.y, 0))
            let dist = q.distance(to: Vec3(p.x, p.y, 0))
            if best == nil || dist < best!.3 {
                let dir = (b - a).normalized
                let perp = (p - a).cross(dir) * -1
                best = (i, t * seg.length, perp, dist)
            }
        }
        return best.map { (segment: $0.0, distance: $0.1, perpendicular: $0.2) }
    }
}
