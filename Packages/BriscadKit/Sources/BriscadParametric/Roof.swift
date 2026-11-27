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

    public struct Rainwater: Codable, Sendable, Equatable, Hashable {
        /// Where the downpipes end (local z, usually the ground).
        public var downpipeBottomZ: Double
        public var gutterWidth: Double
        public var downpipeSize: Double
        public init(downpipeBottomZ: Double = 0, gutterWidth: Double = 125, downpipeSize: Double = 80) {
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
                rainwater: Rainwater? = nil) {
        self.rainwater = rainwater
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

    /// Roof underside height above baseZ at a local point, nil outside the footprint.
    public func height(at p: Vec2) -> Double? {
        let u = ridgeAlongX ? p.y - origin.y : p.x - origin.x
        let v = ridgeAlongX ? p.x - origin.x : p.y - origin.y
        let span = ridgeAlongX ? size.y : size.x
        let len = ridgeAlongX ? size.x : size.y
        guard u >= -overhang, u <= span + overhang, v >= -overhang, v <= len + overhang else { return nil }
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
        let v0 = -o, v1 = len + o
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
            let eave0 = xy(uEave, va), eave1 = xy(uEave, vb), ridge0 = xy(uRidge, va), ridge1 = xy(uRidge, vb)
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
        for p in pieces {
            let out: Double = p.side == 0 ? -1 : 1
            let uEave = p.side == 0 ? -p.overhang : span + p.overhang
            let zE = spec.baseZ + spec.eaveHeight - p.overhang * s
            // Gutter: an open channel just outside and below the eave edge.
            let g0 = uEave - out * 10, g1 = uEave + out * (gw - 10)
            box(g0, g1, p.va, p.vb, zE - 100, zE - 90)                       // bottom
            box(g1 - out * 4, g1, p.va, p.vb, zE - 100, zE - 10)             // outer lip
            box(g0, g0 + out * 4, p.va, p.vb, zE - 100, zE - 30)             // inner side
            for v in [p.va, p.vb] { box(g0, g1, v - 2, v + 2, zE - 100, zE - 10) }   // end caps
            // Downpipes near both ends of the piece where it ends at a gable or a step.
            let uPipe = (g0 + g1) / 2
            let wallU = p.side == 0 ? -(pd / 2 + 40) : span + pd / 2 + 40
            let extended = p.overhang > spec.overhang + 1
            for (k, v) in [p.va + 250, p.vb - 250].enumerated() where p.vb - p.va > 600 {
                _ = k
                let zTop = zE - 100
                if extended {
                    box(uPipe - pd / 2, uPipe + pd / 2, v - pd / 2, v + pd / 2, rw.downpipeBottomZ, zTop)
                } else {
                    // Outlet, swan neck back to the wall, then down the wall.
                    box(uPipe - pd / 2, uPipe + pd / 2, v - pd / 2, v + pd / 2, zTop - 200, zTop)
                    box(min(uPipe, wallU) - pd / 2, max(uPipe, wallU) + pd / 2, v - pd / 2, v + pd / 2, zTop - 300, zTop - 200)
                    box(wallU - pd / 2, wallU + pd / 2, v - pd / 2, v + pd / 2, rw.downpipeBottomZ, zTop - 200)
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
        var gutter = 2 * (len + 2 * o), pipes = 4
        if let e = spec.eaveExtension, e.to > e.from, min(e.to, len + o) < len + o || e.from > -o { pipes += 2 }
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
