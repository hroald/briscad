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
        /// Outline of each opening in the middle of the wall (for glass in elevations).
        public var openingOutlines: [(kind: WallOpening.Kind, points: [Vec3])]
    }

    public static func generate(_ spec: WallSpec) -> Output {
        guard spec.isValid else {
            return Output(mesh: TriMesh(), left: [], right: [], footprint: Polygon2(outer: []), snapPoints: [], faceSegments: [], openingOutlines: [])
        }
        let (left, right) = offsetLines(spec)
        let z0 = spec.baseZ, z1 = spec.baseZ + spec.height
        // Material slots: 0 inside face, 1 outside face (exterior walls), 2 top and ends,
        // 3 glass, 4 door leaves, 5 frames and bars. A counter-clockwise closed exterior wall
        // has its outside on the right.
        let ccw = spec.closed && Polygon2.signedArea(spec.points) > 0
        let leftSlot: UInt8 = spec.isExterior ? (spec.closed ? (ccw ? 0 : 1) : 0) : 0
        let rightSlot: UInt8 = spec.isExterior ? (spec.closed ? (ccw ? 1 : 0) : 1) : 0
        var mesh = TriMesh()
        var faceSegments: [(Vec2, Vec2)] = []
        var openingOutlines: [(kind: WallOpening.Kind, points: [Vec3])] = []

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
            // Each face has its own extent along the segment: at a mitred corner the outer
            // face starts before the centreline corner and the inner face after it. An opening
            // may run into the mitre zone (a glass corner); its cut is clipped per face and the
            // jamb between the faces then follows the mitre.
            let faceStartL = (left[i] - ca).dot(dir), faceStartR = (right[i] - ca).dot(dir)
            let faceEndL = (left[(i + 1) % left.count] - ca).dot(dir), faceEndR = (right[(i + 1) % right.count] - ca).dot(dir)
            let faceStart = min(faceStartL, faceStartR), faceEnd = max(faceEndL, faceEndR)

            // Openings as polygons on both faces, plus one reveal per outline edge.
            // Openings that reach the floor become notches in the face outline instead of holes.
            struct Cut { var l: [Vec3]; var r: [Vec3]; var s0: Double; var floor: Bool }
            var cuts: [Cut] = []
            // Openings that touch or overlap along the wall are pushed apart by a hair so the
            // face outline never degenerates (two floor notches meeting would form a spike).
            var usedRanges: [(Double, Double)] = []
            for o in openings.sorted(by: { $0.offset < $1.offset }) {
                let margin = 1.0
                let lo = faceStart + margin, hi = faceEnd - margin
                var w = min(o.width, hi - lo)
                guard w > 10 else { continue }
                var s0 = min(max(o.offset, lo), hi - w)
                if let prevEnd = usedRanges.map(\.1).max(), s0 < prevEnd + 2 {
                    s0 = prevEnd + 2
                    w = min(w, hi - s0)
                    guard w > 10 else { continue }
                }
                usedRanges.append((s0, s0 + w))
                let floor = o.sill <= Tolerance.length
                let zb = floor ? z0 : z0 + o.sill
                // Keep the opening below the wall top: rectangles are limited by the lowest
                // top across their width, sloped shapes (following a roof) vertex by vertex.
                let topAtOpening = min(spec.topHeight(segment: i, at: s0), spec.topHeight(segment: i, at: s0 + w),
                                       spec.topHeight(segment: i, at: s0 + w / 2))
                let h: Double
                if case .rectangle = o.shape { h = min(o.height, z0 + topAtOpening - 1 - zb) } else { h = o.height }
                guard h > 10 else { continue }
                var shape = o.shape.outline(width: w, height: h)
                for k in shape.indices {
                    let limit = z0 + spec.topHeight(segment: i, at: s0 + shape[k].x) - 1 - zb
                    shape[k].y = min(shape[k].y, limit)
                }
                guard shape.map(\.y).max() ?? 0 > 10 else { continue }
                /// The shape clipped to one face's extent along the segment (x clamped).
                func clipped(_ from: Double, _ to: Double) -> [Vec2] {
                    let a = max(s0, from + margin) - s0, b = min(s0 + w, to - margin) - s0
                    guard b - a > 10 else { return [] }
                    return shape.map { Vec2(min(max($0.x, a), b), $0.y) }
                }
                func point(_ q: Vec2, _ off: Double) -> Vec3 {
                    let c2 = ca + dir * (s0 + q.x) + n * off
                    return lift(c2, zb + q.y)
                }
                let lShape = clipped(faceStartL, faceEndL), rShape = clipped(faceStartR, faceEndR)
                let mShape = clipped((faceStartL + faceStartR) / 2, (faceEndL + faceEndR) / 2)
                let lpts = lShape.map { point($0, oL) }, rpts = rShape.map { point($0, oR) }
                guard !lpts.isEmpty || !rpts.isEmpty else { continue }
                cuts.append(Cut(l: lpts, r: rpts, s0: s0, floor: floor))
                if !mShape.isEmpty { openingOutlines.append((o.kind, mShape.map { point($0, (oL + oR) / 2) })) }
                // Frame bars (mullions and transoms) across the glass at mid-wall, clipped to the shape.
                if !mShape.isEmpty, !o.mullions.isEmpty || !o.transoms.isEmpty {
                    let bw = max(10, o.barWidth), bd = 2 * bw
                    let mid = (oL + oR) / 2
                    /// Vertical extent of the shape along x = q, or nil outside it.
                    func vertical(at q: Double) -> (Double, Double)? {
                        var ys: [Double] = []
                        for k in mShape.indices {
                            let a = mShape[k], b = mShape[(k + 1) % mShape.count]
                            if (a.x <= q && q <= b.x) || (b.x <= q && q <= a.x), abs(b.x - a.x) > 1e-9 {
                                ys.append(a.y + (b.y - a.y) * (q - a.x) / (b.x - a.x))
                            }
                        }
                        guard let lo = ys.min(), let hi = ys.max(), hi - lo > 1 else { return nil }
                        return (lo, hi)
                    }
                    func horizontal(at q: Double) -> (Double, Double)? {
                        var xs: [Double] = []
                        for k in mShape.indices {
                            let a = mShape[k], b = mShape[(k + 1) % mShape.count]
                            if (a.y <= q && q <= b.y) || (b.y <= q && q <= a.y), abs(b.y - a.y) > 1e-9 {
                                xs.append(a.x + (b.x - a.x) * (q - a.y) / (b.y - a.y))
                            }
                        }
                        guard let lo = xs.min(), let hi = xs.max(), hi - lo > 1 else { return nil }
                        return (lo, hi)
                    }
                    func bar(x0: Double, x1: Double, y0: Double, y1: Double) {
                        let ring = [Vec2(x0, y0), Vec2(x1, y0), Vec2(x1, y1), Vec2(x0, y1)].map { point($0, mid - bd / 2) }
                        let plane = Plane(origin: ring[0], normal: Vec3(n.x, n.y, 0))
                        let poly = Polygon2(outer: ring.map { plane.to2D($0) }).normalized()
                        mesh.append(TriMesh.extrude(poly, on: plane, height: bd), slot: 5)
                    }
                    for m in o.mullions where m > bw && m < w - bw {
                        if let (lo, hi) = vertical(at: m) { bar(x0: m - bw / 2, x1: m + bw / 2, y0: lo, y1: hi) }
                    }
                    for tr in o.transoms where tr > bw {
                        if let (lo, hi) = horizontal(at: tr) { bar(x0: lo, x1: hi, y0: tr - bw / 2, y1: tr + bw / 2) }
                    }
                }
                // Glass pane, frame and door leaf at mid-wall (slots 3, 5 and 4) so the viewport
                // can show or hide them.
                if !mShape.isEmpty, o.kind != .opening {
                    let mid = (oL + oR) / 2
                    let fw = max(10, o.barWidth), fd = 2 * fw
                    let plane = Plane(origin: point(.zero, mid - fd / 2), normal: Vec3(n.x, n.y, 0))
                    let centre = mShape.reduce(Vec2.zero, +) / Double(mShape.count)
                    for k in mShape.indices {
                        let a = mShape[k], b2 = mShape[(k + 1) % mShape.count]
                        if o.kind == .door, abs(a.y) < 1e-6, abs(b2.y) < 1e-6 { continue }   // no sill on a door
                        let e = (b2 - a)
                        guard e.length > fw * 2 else { continue }
                        var inward = Vec2(-e.y, e.x).normalized
                        if inward.dot(centre - (a + b2) * 0.5) < 0 { inward = -inward }
                        let ring = [a, b2, b2 + inward * fw, a + inward * fw].map { point($0, mid - fd / 2) }
                        let poly = Polygon2(outer: ring.map { plane.to2D($0) }).normalized()
                        mesh.append(TriMesh.extrude(poly, on: plane, height: fd), slot: 5)
                    }
                    if o.kind == .window {
                        let gplane = Plane(origin: point(.zero, mid - 12), normal: Vec3(n.x, n.y, 0))
                        let pane = Polygon2(outer: mShape.map { gplane.to2D(point($0, mid - 12)) }).normalized()
                        mesh.append(TriMesh.extrude(pane, on: gplane, height: 24), slot: 3)
                    } else if o.kind == .door, let hmax = mShape.map(\.y).max() {
                        // Leaf hinged at the start or end jamb, swung towards the chosen face.
                        let gap = 6.0, leafT = 40.0
                        let hingeS = o.hinge == .left ? gap : w - gap
                        let alongDir: Vec2 = o.hinge == .left ? dir : -dir
                        let swing: Vec2 = o.opensToLeft ? n : -n
                        let theta = min(max(o.openAngle, 0), 180) * Double.pi / 180
                        let along2 = alongDir * cos(theta) + swing * sin(theta)
                        let across2 = Vec2(-along2.y, along2.x)
                        let hinge = ca + dir * (s0 + hingeS) + n * mid
                        let origin3 = lift(hinge - across2 * (leafT / 2), zb + 10)
                        let alongV: Vec3 = Vec3(along2.x, along2.y, 0), acrossV: Vec3 = Vec3(across2.x, across2.y, 0)
                        let leafW = w - 2 * gap, leafH = hmax - 20
                        if o.glazed {
                            // Stiles and rails (slot 4) round a pane (slot 3).
                            let stile = 90.0, bottomRail = 160.0
                            let upV: Vec3 = Vec3(0, 0, 1)
                            mesh.append(orientedBox(origin: origin3, alongV * stile, acrossV * leafT, upV * leafH), slot: 4)
                            mesh.append(orientedBox(origin: origin3 + alongV * (leafW - stile), alongV * stile, acrossV * leafT, upV * leafH), slot: 4)
                            mesh.append(orientedBox(origin: origin3 + alongV * stile, alongV * (leafW - 2 * stile), acrossV * leafT, upV * bottomRail), slot: 4)
                            mesh.append(orientedBox(origin: origin3 + alongV * stile + upV * (leafH - stile), alongV * (leafW - 2 * stile), acrossV * leafT, upV * stile), slot: 4)
                            let paneOrigin: Vec3 = origin3 + alongV * stile + acrossV * (leafT / 2 - 12) + upV * bottomRail
                            mesh.append(orientedBox(origin: paneOrigin, alongV * (leafW - 2 * stile), acrossV * 24, upV * (leafH - bottomRail - stile)), slot: 3)
                        } else {
                            let leaf = orientedBox(origin: origin3, alongV * leafW, acrossV * leafT, Vec3(0, 0, leafH))
                            mesh.append(leaf, slot: 4)
                        }
                        // Lever handles (dørvridere) on both faces, 1 m above the floor, 75 mm in
                        // from the leaf's free edge, the lever pointing back towards the hinge.
                        let reach = w - 2 * gap - 75
                        let a3 = Vec3(along2.x, along2.y, 0), c3 = Vec3(across2.x, across2.y, 0)
                        let atHandle = lift(hinge + along2 * reach, zb + 1000)
                        for side in [1.0, -1.0] {
                            let outward: Vec3 = c3 * side
                            let face: Vec3 = atHandle + outward * (leafT / 2)
                            // Boxes grow along +c3, so on the far face start them further out.
                            let shift: (Double) -> Vec3 = { depth in side > 0 ? Vec3.zero : c3 * -depth }
                            let up: Vec3 = Vec3(0, 0, 1)
                            let rose: Vec3 = face - a3 * 25 - up * 25 + shift(10)
                            mesh.append(orientedBox(origin: rose, a3 * 50, c3 * 10, up * 50), slot: 6)
                            let neck: Vec3 = face - a3 * 8 - up * 8 + shift(50)
                            mesh.append(orientedBox(origin: neck, a3 * 16, c3 * 50, up * 16), slot: 6)
                            let leverBase: Vec3 = face + outward * 50
                            let lever: Vec3 = leverBase - a3 * 130 - up * 9 + shift(18)
                            mesh.append(orientedBox(origin: lever, a3 * 138, c3 * 18, up * 18), slot: 6)
                        }
                    }
                }
                // Reveals face into the opening (towards its centre), skipping the floor edge of a door.
                guard lpts.count == rpts.count else { continue }
                let centre = shape.reduce(Vec2.zero, +) / Double(shape.count)
                for i in shape.indices {
                    let j = (i + 1) % shape.count
                    let a = shape[i], b = shape[j]
                    if floor, abs(a.y) < 1e-6, abs(b.y) < 1e-6 { continue }
                    let quad = [lpts[i], lpts[j], rpts[j], rpts[i]]
                    // A clipped jamb can collapse on one face; skip degenerate quads.
                    guard quad[0].distance(to: quad[1]) > 1e-6 || quad[2].distance(to: quad[3]) > 1e-6 else { continue }
                    let mid = (a + b) * 0.5
                    let inward = (centre - mid)
                    let edgeDir = (b - a).normalized
                    // Perpendicular to the edge, pointing towards the centre.
                    var nrm = Vec2(-edgeDir.y, edgeDir.x)
                    if nrm.dot(inward) < 0 { nrm = -nrm }
                    var normal3 = Vec3(dir.x * nrm.x, dir.y * nrm.x, nrm.y)
                    // Slanted jambs (into a mitre) take their true normal.
                    let g = (quad[1] - quad[0]).cross(quad[3] - quad[0])
                    if !g.isZeroLength { normal3 = g.normalized.dot(normal3) < 0 ? -g.normalized : g.normalized }
                    // Reveals take the "top and ends" material (trim), not the inside paint.
                    addQuad(&mesh, quad, normal: normal3, slot: 2)
                }
            }

            let leftNormal = Vec3(n.x, n.y, 0)
            let L0 = left[i], L1 = left[(i + 1) % left.count]
            let R0 = right[i], R1 = right[(i + 1) % right.count]
            // Face outlines along the bottom with floor-level openings notched out. The left
            // face runs with s, the right face against it.
            // Top edge: flat, or rising to a ridge for gable segments. Offset faces are
            // parametrised by the centreline distance, so the ridge sits at the same s.
            let gable = spec.gables[i].flatMap { $0.ridgeHeight > spec.height ? $0 : nil }
            func top(_ s: Double) -> Double { z0 + spec.topHeight(segment: i, at: s) }
            let ridgeL = gable.map { lift(ca + dir * $0.ridgeOffset + n * oL, top($0.ridgeOffset)) }
            let ridgeR = gable.map { lift(ca + dir * $0.ridgeOffset + n * oR, top($0.ridgeOffset)) }
            let leftOutline: [Vec3] = {
                var ring: [Vec3] = [lift(L0, z0)]
                for c in cuts.filter({ $0.floor && !$0.l.isEmpty }).sorted(by: { $0.s0 < $1.s0 }) {
                    ring.append(c.l[0])
                    ring += c.l.dropFirst().reversed()
                }
                ring += [lift(L1, z0), lift(L1, z1)]
                if let r = ridgeL { ring.append(r) }
                ring.append(lift(L0, z1))
                return ring
            }()
            let rightOutline: [Vec3] = {
                var ring: [Vec3] = [lift(R1, z0)]
                for c in cuts.filter({ $0.floor && !$0.r.isEmpty }).sorted(by: { $0.s0 > $1.s0 }) {
                    ring += c.r.dropFirst()
                    ring.append(c.r[0])
                }
                ring += [lift(R0, z0), lift(R0, z1)]
                if let r = ridgeR { ring.append(r) }
                ring.append(lift(R1, z1))
                return ring
            }()
            // Top cap per segment (sloped for gables).
            if let rl = ridgeL, let rr = ridgeR {
                let up0 = (rl - lift(L0, z1)).cross(lift(R0, z1) - lift(L0, z1)).normalized
                addQuad(&mesh, [lift(L0, z1), rl, rr, lift(R0, z1)], normal: up0.z < 0 ? -up0 : up0, slot: 2)
                let up1 = (lift(L1, z1) - rl).cross(rr - rl).normalized
                addQuad(&mesh, [rl, lift(L1, z1), lift(R1, z1), rr], normal: up1.z < 0 ? -up1 : up1, slot: 2)
            } else {
                addQuad(&mesh, [lift(L0, z1), lift(L1, z1), lift(R1, z1), lift(R0, z1)], normal: .unitZ, slot: 2)
            }
            addFace(&mesh, outer: leftOutline, holes: cuts.filter { !$0.floor && !$0.l.isEmpty }.map(\.l), normal: leftNormal, slot: leftSlot)
            addFace(&mesh, outer: rightOutline, holes: cuts.filter { !$0.floor && !$0.r.isEmpty }.map(\.r), normal: -leftNormal, slot: rightSlot)
            faceSegments.append((L0, L1))
            faceSegments.append((R0, R1))
        }

        // End caps for open walls.
        if !spec.closed, let lf = left.first, let rf = right.first, let ll = left.last, let rl = right.last {
            let (a0, b0) = spec.segment(0)
            let d0 = (b0 - a0).normalized
            addQuad(&mesh, [lift(rf, z0), lift(lf, z0), lift(lf, z1), lift(rf, z1)], normal: Vec3(-d0.x, -d0.y, 0), slot: 2)
            let (a1, b1) = spec.segment(spec.segmentCount - 1)
            let d1 = (b1 - a1).normalized
            addQuad(&mesh, [lift(ll, z0), lift(rl, z0), lift(rl, z1), lift(ll, z1)], normal: Vec3(d1.x, d1.y, 0), slot: 2)
            faceSegments.append((lf, rf))
            faceSegments.append((ll, rl))
        }

        // Bottom (the top is capped per segment above).
        let footprint = footprintPolygon(left: left, right: right, closed: spec.closed)
        mesh.addFace(footprint, on: Plane(origin: Vec3(0, 0, z0), normal: .unitZ), flip: true)

        var snaps: [Vec3] = []
        for p in left + right { snaps.append(lift(p, z0)); snaps.append(lift(p, z1)) }
        for (i, g) in spec.gables where i < spec.segmentCount {
            let (a, b) = spec.segment(i)
            let d = (b - a).normalized
            snaps.append(lift(a + d * g.ridgeOffset, z0 + g.ridgeHeight))
        }
        for p in spec.points { snaps.append(lift(p, z0)) }
        return Output(mesh: mesh, left: left, right: right, footprint: footprint, snapPoints: snaps, faceSegments: faceSegments, openingOutlines: openingOutlines)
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

    private static func addQuad(_ mesh: inout TriMesh, _ pts: [Vec3], normal: Vec3, slot: UInt8 = 0) {
        addFace(&mesh, outer: pts, holes: [], normal: normal, slot: slot)
    }

    private static func addFace(_ mesh: inout TriMesh, outer: [Vec3], holes: [[Vec3]], normal: Vec3, slot: UInt8 = 0) {
        let plane = Plane(origin: outer[0], normal: normal)
        let poly = Polygon2(outer: outer.map { plane.to2D($0) }, holes: holes.map { $0.map { plane.to2D($0) } })
        let first = mesh.triangleCount
        mesh.addFace(poly.normalized(), on: plane)
        mesh.setSlot(slot, fromTriangle: first)
    }

    /// Box spanned by an origin and three edge vectors (not necessarily axis-aligned).
    private static func orientedBox(origin o: Vec3, _ a: Vec3, _ b: Vec3, _ c: Vec3) -> TriMesh {
        var m = TriMesh()
        let p = [o, o + a, o + a + b, o + b, o + c, o + a + c, o + a + b + c, o + b + c]
        func quad(_ i: Int, _ j: Int, _ k: Int, _ l: Int) {
            let n = (p[j] - p[i]).cross(p[l] - p[i]).normalized
            addQuad(&m, [p[i], p[j], p[k], p[l]], normal: n)
        }
        quad(0, 3, 2, 1)   // bottom (-c)
        quad(4, 5, 6, 7)   // top (+c)
        quad(0, 1, 5, 4)   // -b side
        quad(1, 2, 6, 5)   // +a side
        quad(2, 3, 7, 6)   // +b side
        quad(3, 0, 4, 7)   // -a side
        return m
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
