import BriscadCore
import BriscadGeometry
import Foundation

/// A gable (saddle) roof over a rectangle. The ridge runs along the rectangle's long
/// axis unless `ridgeAlongX` says otherwise. Eave height is measured at the wall line.
public struct RoofSpec: Codable, Sendable, Equatable, Hashable {
    /// Rectangle of the walls the roof sits on (local XY).
    public var origin: Vec2
    public var size: Vec2
    public var ridgeAlongX: Bool
    /// Height of the roof underside at the eave wall line, above baseZ.
    public var eaveHeight: Double
    public var baseZ: Double
    /// Pitch in degrees.
    public var pitch: Double
    public var overhang: Double
    public var thickness: Double
    /// One eave carried further out over part of the length (a roof over a terrace).
    public var eaveExtension: EaveExtension?
    /// Gutters along the eaves and downpipes at the corners; nil for none.
    public var rainwater: Rainwater?
    /// Wooden verge boards (vindskier) along the gable edges: depth below the roof edge; nil for none.
    public var vergeBoardDepth: Double?
    /// The roof runs into a crossing roof at its start (the gable end at the origin): the
    /// slopes stop at the valleys where they meet that roof's top surface.
    public var abutment: Abutment?

    /// A crossing roof that this one runs into, given along this roof's ridge: its top
    /// surface rises from its eave line towards this roof's origin end.
    public struct Abutment: Codable, Sendable, Equatable, Hashable {
        /// Where the other roof's eave line crosses this roof's ridge line, measured from the
        /// origin along the ridge.
        public var eaveAt: Double
        /// The other roof's top surface at its eave line, above baseZ.
        public var eaveTopHeight: Double
        /// The other roof's pitch, degrees.
        public var pitch: Double
        public init(eaveAt: Double, eaveTopHeight: Double, pitch: Double) {
            self.eaveAt = eaveAt
            self.eaveTopHeight = eaveTopHeight
            self.pitch = pitch
        }
    }

    public struct Rainwater: Codable, Sendable, Equatable, Hashable {
        /// Where the downpipes end (local z, usually the ground).
        public var downpipeBottomZ: Double
        public var gutterWidth: Double
        public var downpipeSize: Double
        /// Where the extended eave is carried by columns: their line (distance out from the wall
        /// line) and positions along the eave. Downpipes there run down the end columns.
        public var columnLine: Double?
        public var columnPositions: [Double]
        public var columnSize: Double
        public init(downpipeBottomZ: Double = 0, gutterWidth: Double = 125, downpipeSize: Double = 80,
                    columnLine: Double? = nil, columnPositions: [Double] = [], columnSize: Double = 120) {
            self.columnLine = columnLine
            self.columnPositions = columnPositions
            self.columnSize = columnSize
            self.downpipeBottomZ = downpipeBottomZ
            self.gutterWidth = gutterWidth
            self.downpipeSize = downpipeSize
        }
    }

    public struct EaveExtension: Codable, Sendable, Equatable, Hashable {
        /// 0 = the eave on the low side across the ridge (south when the ridge runs along x), 1 = the other.
        public var side: Int
        /// Range along the ridge, measured from the rectangle's origin.
        public var from: Double
        public var to: Double
        /// Extra depth beyond the normal overhang.
        public var extra: Double
        public init(side: Int, from: Double, to: Double, extra: Double) {
            self.side = side
            self.from = from
            self.to = to
            self.extra = extra
        }
    }

    public init(origin: Vec2, size: Vec2, ridgeAlongX: Bool = true, eaveHeight: Double, baseZ: Double = 0,
                pitch: Double = 30, overhang: Double = 500, thickness: Double = 300, eaveExtension: EaveExtension? = nil,
                rainwater: Rainwater? = nil, vergeBoardDepth: Double? = nil, abutment: Abutment? = nil) {
        self.abutment = abutment
        self.rainwater = rainwater
        self.vergeBoardDepth = vergeBoardDepth
        self.eaveExtension = eaveExtension
        self.origin = origin
        self.size = size
        self.ridgeAlongX = ridgeAlongX
        self.eaveHeight = eaveHeight
        self.baseZ = baseZ
        self.pitch = pitch
        self.overhang = overhang
        self.thickness = thickness
    }

    public var slope: Double { tan(pitch * .pi / 180) }
    /// Half span perpendicular to the ridge.
    public var halfSpan: Double { (ridgeAlongX ? size.y : size.x) / 2 }
    public var ridgeHeight: Double { eaveHeight + halfSpan * slope }

    /// Where the slopes start along the ridge at `u` across it: the gable overhang, or the
    /// valley with the abutting roof (where the two top surfaces meet).
    public func start(atAcross u: Double) -> Double {
        guard let a = abutment else { return -overhang }
        let top = eaveHeight + (halfSpan - abs(u - halfSpan)) * slope + thickness
        return a.eaveAt - (top - a.eaveTopHeight) / tan(a.pitch * .pi / 180)
    }

    /// Roof underside height above baseZ at a local point, nil outside the footprint.
    public func height(at p: Vec2) -> Double? {
        let u = ridgeAlongX ? p.y - origin.y : p.x - origin.x
        let v = ridgeAlongX ? p.x - origin.x : p.y - origin.y
        let span = ridgeAlongX ? size.y : size.x
        let len = ridgeAlongX ? size.x : size.y
        guard u >= -overhang, u <= span + overhang, v >= start(atAcross: u), v <= len + overhang else { return nil }
        return eaveHeight + (halfSpan - abs(u - halfSpan)) * slope
    }
}

public enum RoofGenerator {
    public static func mesh(_ spec: RoofSpec) -> TriMesh {
        var mesh = TriMesh()
        let s = spec.slope
        let o = spec.overhang
        let t = spec.thickness
        // Work in (u across the ridge, v along the ridge) then map to XY.
        let span = spec.ridgeAlongX ? spec.size.y : spec.size.x
        let len = spec.ridgeAlongX ? spec.size.x : spec.size.y
        func xy(_ u: Double, _ v: Double) -> Vec2 {
            spec.ridgeAlongX ? Vec2(spec.origin.x + v, spec.origin.y + u) : Vec2(spec.origin.x + u, spec.origin.y + v)
        }
        func z(_ u: Double) -> Double { spec.baseZ + spec.eaveHeight + (spec.halfSpan - abs(u - spec.halfSpan)) * s }
        let v1 = len + o
        // With an abutment both eaves start at the same valley point (equal eave heights).
        let v0 = spec.start(atAcross: -o)
        // Each slope: a slab from the eave (u = -o or span + o) to the ridge (u = halfSpan),
        // in pieces along the ridge where one eave is carried further out.
        var pieces: [(side: Int, va: Double, vb: Double, overhang: Double)] = []
        for side in [0, 1] {
            if let e = spec.eaveExtension, e.side == side, e.to > e.from {
                let a = max(v0, min(e.from, v1)), b = max(v0, min(e.to, v1))
                if a > v0 { pieces.append((side, v0, a, o)) }
                pieces.append((side, a, b, o + e.extra))
                if b < v1 { pieces.append((side, b, v1, o)) }
            } else {
                pieces.append((side, v0, v1, o))
            }
        }
        for (side, va, vb, oh) in pieces {
            let uEave = side == 0 ? -oh : span + oh
            let uRidge = spec.halfSpan
            // At an abutment the start edge runs along the valley, from the eave up to the ridge.
            let ridgeStart = va <= v0 + 1 && spec.abutment != nil ? spec.start(atAcross: uRidge) : va
            let eave0 = xy(uEave, va), eave1 = xy(uEave, vb), ridge0 = xy(uRidge, ridgeStart), ridge1 = xy(uRidge, vb)
            let zE = spec.baseZ + spec.eaveHeight - oh * s, zR = z(uRidge)
            // Thickness measured vertically (simple and good enough for a model).
            let bottom = [Vec3(eave0.x, eave0.y, zE), Vec3(eave1.x, eave1.y, zE), Vec3(ridge1.x, ridge1.y, zR), Vec3(ridge0.x, ridge0.y, zR)]
            let top = bottom.map { Vec3($0.x, $0.y, $0.z + t) }
            let up = (bottom[1] - bottom[0]).cross(bottom[3] - bottom[0]).normalized
            let outward = up.z < 0 ? -up : up
            addQuad(&mesh, top, normal: outward)
            addQuad(&mesh, bottom, normal: -outward)
            // Eave edge.
            let eaveN = spec.ridgeAlongX ? Vec3(0, side == 0 ? -1 : 1, 0) : Vec3(side == 0 ? -1 : 1, 0, 0)
            addQuad(&mesh, [bottom[0], bottom[1], top[1], top[0]], normal: eaveN)
            // Gable ends.
            let endN = spec.ridgeAlongX ? Vec3(-1, 0, 0) : Vec3(0, -1, 0)
            addQuad(&mesh, [bottom[0], top[0], top[3], bottom[3]], normal: endN)
            addQuad(&mesh, [bottom[1], bottom[2], top[2], top[1]], normal: -endN)
        }
        mesh.assignSlotsByNormal(up: 0, down: 1, side: 1)   // covering, underside and edges
        mesh.append(rainwaterMesh(spec, pieces: pieces), slot: 2)
        // Verge boards on the gable edges: a 28 mm board from eave to ridge, covering the roof
        // edge and reaching vergeBoardDepth below it.
        if let depth = spec.vergeBoardDepth {
            var verge = TriMesh(), flashing = TriMesh()
            let board = 28.0
            for (side, va, vb, oh) in pieces {
                let uEave = side == 0 ? -oh : span + oh
                let zE = spec.baseZ + spec.eaveHeight - oh * s, zR = z(spec.halfSpan)
                for (v, outward) in [(va, -1.0), (vb, 1.0)] where (outward < 0 && va <= v0 + 1 && spec.abutment == nil) || (outward > 0 && vb >= v1 - 1) {
                    let vIn = v, vOut = v + outward * board
                    let n = (xy(0, 1) - xy(0, 0)).normalized
                    func sweep(_ profile: [(Double, Double)], from va: Double, width: Double, into m: inout TriMesh) {
                        let ring = profile.map { u, zz -> Vec3 in let q = xy(u, va); return Vec3(q.x, q.y, zz) }
                        let plane = Plane(origin: ring[0], normal: Vec3(n.x, n.y, 0))
                        m.append(TriMesh.extrude(Polygon2(outer: ring.map { plane.to2D($0) }).normalized(), on: plane, height: width))
                    }
                    // The board: from just above the roof surface to `depth` below the roof edge.
                    sweep([(uEave, zE + t + 15), (spec.halfSpan, zR + t + 15), (spec.halfSpan, zR - depth), (uEave, zE - depth)],
                          from: min(vIn, vOut), width: board, into: &verge)
                    // Flashing (vindskibeslag) over the board, lapping 100 mm onto the roofing.
                    let lapStart = outward < 0 ? vOut - 5 : vIn - 100
                    sweep([(uEave, zE + t + 15), (spec.halfSpan, zR + t + 15), (spec.halfSpan, zR + t + 18), (uEave, zE + t + 18)],
                          from: lapStart, width: board + 105, into: &flashing)
                }
            }
            mesh.append(verge, slot: 3)
            mesh.append(flashing, slot: 4)
        }
        return mesh
    }

    /// Gutters under each eave piece and downpipes at the ends of each eave: back to the
    /// wall with a swan neck where the eave is a normal overhang, straight down where the
    /// eave is carried out over a terrace.
    static func rainwaterMesh(_ spec: RoofSpec, pieces: [(side: Int, va: Double, vb: Double, overhang: Double)]) -> TriMesh {
        guard let rw = spec.rainwater else { return TriMesh() }
        var m = TriMesh()
        let s = spec.slope, span = spec.ridgeAlongX ? spec.size.y : spec.size.x
        func xy(_ u: Double, _ v: Double) -> Vec2 {
            spec.ridgeAlongX ? Vec2(spec.origin.x + v, spec.origin.y + u) : Vec2(spec.origin.x + u, spec.origin.y + v)
        }
        /// Axis-aligned box from (u, v) ranges and z range.
        func box(_ u0: Double, _ u1: Double, _ v0: Double, _ v1: Double, _ z0: Double, _ z1: Double) {
            let a = xy(min(u0, u1), min(v0, v1)), b = xy(max(u0, u1), max(v0, v1))
            let lo = Vec3(min(a.x, b.x), min(a.y, b.y), min(z0, z1)), hi = Vec3(max(a.x, b.x), max(a.y, b.y), max(z0, z1))
            m.append(TriMesh.box(origin: lo, size: hi - lo))
        }
        let gw = rw.gutterWidth, pd = rw.downpipeSize
        /// World point from (u, v, z).
        func P(_ u: Double, _ v: Double, _ z: Double) -> Vec3 { let q = xy(u, v); return Vec3(q.x, q.y, z) }
        let vDir: Vec3 = { let a = P(0, 0, 0), b = P(0, 1, 0); return (b - a).normalized }()
        let uDir: Vec3 = { let a = P(0, 0, 0), b = P(1, 0, 0); return (b - a).normalized }()
        /// Extrudes a profile given in (u, z) from v0 to v1.
        func sweepAlongV(_ profile: [(Double, Double)], _ v0: Double, _ v1: Double) {
            let pts = profile.map { P($0.0, v0, $0.1) }
            let plane = Plane(origin: pts[0], normal: vDir)
            m.append(TriMesh.extrude(Polygon2(outer: pts.map { plane.to2D($0) }).normalized(), on: plane, height: v1 - v0))
        }
        /// A round tube between two points (vertical or along u), `segments` sided.
        func tube(from a: Vec3, to b: Vec3, radius: Double) {
            let d = b - a
            guard d.length > 1 else { return }
            let axis = d.normalized
            let side = abs(axis.z) > 0.9 ? uDir : Vec3(0, 0, 1)
            let e1 = axis.cross(side).normalized, e2 = axis.cross(e1).normalized
            let ring = (0..<16).map { k -> Vec3 in
                let t = Double(k) / 16 * 2 * .pi
                return a + e1 * (cos(t) * radius) + e2 * (sin(t) * radius)
            }
            let plane = Plane(origin: a, normal: axis)
            m.append(TriMesh.extrude(Polygon2(outer: ring.map { plane.to2D($0) }).normalized(), on: plane, height: d.length))
        }
        for p in pieces {
            let out: Double = p.side == 0 ? -1 : 1
            let uEave = p.side == 0 ? -p.overhang : span + p.overhang
            let zE = spec.baseZ + spec.eaveHeight - p.overhang * s
            // Half-round gutter hung just below the eave edge, centre slightly outside it, with a
            // rolled bead on the outer lip.
            let r = gw / 2, wall = 2.5
            let uc = uEave + out * (r - 15), zc = zE - 40
            var profile: [(Double, Double)] = []
            for k in 0...12 { let t = Double.pi + Double(k) / 12 * Double.pi; profile.append((uc + cos(t) * r, zc + sin(t) * r)) }
            for k in (0...12).reversed() { let t = Double.pi + Double(k) / 12 * Double.pi; profile.append((uc + cos(t) * (r - wall), zc + sin(t) * (r - wall))) }
            sweepAlongV(profile, p.va, p.vb)
            let beadU = uc + out * r
            sweepAlongV((0..<8).map { k in let t = Double(k) / 8 * 2 * .pi; return (beadU + cos(t) * 6, zc + sin(t) * 6) }, p.va, p.vb)
            // End caps.
            for v in [p.va, p.vb - 2] {
                let cap = (0...12).map { k -> (Double, Double) in let t = Double.pi + Double(k) / 12 * Double.pi; return (uc + cos(t) * r, zc + sin(t) * r) }
                sweepAlongV(cap, v, v + 2)
            }
            // Downpipes follow the building. A normal eave drains at the gable corners: an outlet,
            // a swan neck back to the wall and down it. An eave carried out on columns drains
            // down the outer face of its end columns.
            let len = spec.ridgeAlongX ? spec.size.x : spec.size.y
            let extended = p.overhang > spec.overhang + 1
            let neckDrop = 150.0
            if extended, let line = rw.columnLine {
                let cols = rw.columnPositions.filter { $0 >= p.va && $0 <= p.vb }.sorted()
                // One downpipe, down the column at the gable end (the other end meets the plain eave).
                let ends = cols.isEmpty ? [] : [p.vb >= len + spec.overhang - 1 ? cols.last! : cols.first!]
                let pipeU = (p.side == 0 ? -line : span + line) + out * (rw.columnSize / 2 + pd / 2 + 5)
                for v in ends {
                    let outlet = P(uc, v, zc - r + 5)
                    let neckTop = P(uc, v, zc - r - neckDrop), neckFoot = P(pipeU, v, zc - r - 2 * neckDrop)
                    tube(from: neckTop, to: outlet, radius: pd / 2)
                    tube(from: neckFoot, to: neckTop, radius: pd / 2)
                    tube(from: P(pipeU, v, rw.downpipeBottomZ), to: neckFoot, radius: pd / 2)
                }
            } else {
                let wallU = p.side == 0 ? -(pd / 2 + 15) : span + pd / 2 + 15     // 15 mm off the cladding
                var spots: [Double] = []
                if p.va <= -spec.overhang + 1 { spots.append(150) }            // gable corner at the start
                if p.vb >= len + spec.overhang - 1 { spots.append(len - 150) }  // gable corner at the end
                for v in spots {
                    let outlet = P(uc, v, zc - r + 5)
                    let neckTop = P(uc, v, zc - r - neckDrop), neckWall = P(wallU, v, zc - r - 2 * neckDrop)
                    tube(from: neckTop, to: outlet, radius: pd / 2)
                    tube(from: neckWall, to: neckTop, radius: pd / 2)
                    tube(from: P(wallU, v, rw.downpipeBottomZ), to: neckWall, radius: pd / 2)
                    // Brackets (rørholdere) about every 1.5 m, from the pipe back to the wall.
                    var zb = rw.downpipeBottomZ + 300
                    while zb < zc - r - 2 * neckDrop - 100 {
                        let a = P(wallU, v, zb), b = P(p.side == 0 ? 0 : span, v, zb)
                        let lo = Vec3(min(a.x, b.x), min(a.y, b.y), zb - 15), hi = Vec3(max(a.x, b.x), max(a.y, b.y), zb + 15)
                        let thick = Vec3(abs(uDir.x) > 0.5 ? 0 : 20, abs(uDir.y) > 0.5 ? 0 : 20, 0)
                        m.append(TriMesh.box(origin: lo - thick / 2, size: hi - lo + thick))
                        zb += 1500
                    }
                }
            }
        }
        return m
    }

    /// Gutter length and downpipe count and length, for the quantities.
    public static func rainwaterQuantities(_ spec: RoofSpec) -> (gutter: Double, downpipes: Int, downpipeLength: Double) {
        guard let rw = spec.rainwater else { return (0, 0, 0) }
        let len = spec.ridgeAlongX ? spec.size.x : spec.size.y
        let o = spec.overhang
        let gutter = 2 * (len + 2 * o)
        // Two at the plain eave's corners; a side with a terrace extension drains down its end columns.
        let pipes = spec.eaveExtension != nil && rw.columnLine != nil ? 4 : 4
        _ = rw
        let drop = spec.baseZ + spec.eaveHeight - rw.downpipeBottomZ
        return (gutter, pipes, Double(pipes) * drop)
    }

    public static func snapPoints(_ spec: RoofSpec) -> [Vec3] {
        let span = spec.ridgeAlongX ? spec.size.y : spec.size.x
        let len = spec.ridgeAlongX ? spec.size.x : spec.size.y
        func xy(_ u: Double, _ v: Double) -> Vec2 {
            spec.ridgeAlongX ? Vec2(spec.origin.x + v, spec.origin.y + u) : Vec2(spec.origin.x + u, spec.origin.y + v)
        }
        var out: [Vec3] = []
        for v in [-spec.overhang, len + spec.overhang] {
            for u in [-spec.overhang, span + spec.overhang] {
                let p = xy(u, v)
                out.append(Vec3(p.x, p.y, spec.baseZ + spec.eaveHeight))
            }
            let r = xy(spec.halfSpan, v)
            out.append(Vec3(r.x, r.y, spec.baseZ + spec.ridgeHeight))
        }
        return out
    }

    private static func addQuad(_ mesh: inout TriMesh, _ pts: [Vec3], normal: Vec3) {
        let plane = Plane(origin: pts[0], normal: normal)
        let poly = Polygon2(outer: pts.map { plane.to2D($0) }).normalized()
        mesh.addFace(poly, on: plane)
    }
}
