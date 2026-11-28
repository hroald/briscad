import BriscadCore
import BriscadGeometry
import Foundation

/// A free-standing railing (rekkverk) along a plan polyline: posts, a top rail and either
/// balusters at a clear gap or glass infill. Used at galleries, stair wells and balconies.
public struct RailingSpec: Codable, Sendable, Equatable, Hashable {
    public enum Infill: String, Codable, Sendable, CaseIterable, Identifiable {
        case balusters, glass, horizontalBars, framelessGlass, slatWall
        public var id: String { rawValue }
        public var title: String {
            switch self {
            case .slatWall: "Spilevegg (gulv til tak)"
            case .balusters: "Spiler"
            case .glass: "Glass"
            case .horizontalBars: "Liggende stag"
            case .framelessGlass: "Rammeløst glass"
            }
        }
    }

    public enum Location: String, Codable, Sendable, CaseIterable, Identifiable {
        case stair, gallery, balcony
        public var id: String { rawValue }
        public var title: String {
            switch self {
            case .stair: "Trapp eller rampe"
            case .gallery: "Galleri / trappeåpning"
            case .balcony: "Balkong / terrasse"
            }
        }
    }

    public var path: [Vec2]
    public var baseZ: Double
    public var height: Double
    public var infill: Infill
    public var location: Location
    /// Height of the fall the railing protects against (mm), for the 1.2 m rule.
    public var fallHeight: Double
    public var postSize: Double
    public var postSpacing: Double
    public var balusterWidth: Double
    public var balusterGap: Double
    public var railWidth: Double
    public var railDepth: Double
    /// Slat walls: tops cut to a rake, as (distance along the path, height above the base)
    /// knots, linearly interpolated and capped by `height`. Where the slats are cut an oak
    /// cap rail runs along their tops and ties them to the full-height part.
    public var rake: [Vec2]? = nil

    /// Height of the slat tops at a distance along the path.
    public func rakeHeight(at d: Double) -> Double {
        guard let k = rake, let first = k.first, let last = k.last else { return height }
        if d <= first.x { return min(height, first.y) }
        if d >= last.x { return min(height, last.y) }
        for i in 1..<k.count where d <= k[i].x {
            let a = k[i - 1], b = k[i]
            let t = b.x - a.x < 1e-9 ? 0 : (d - a.x) / (b.x - a.x)
            return min(height, a.y + (b.y - a.y) * t)
        }
        return min(height, last.y)
    }

    public init(path: [Vec2], baseZ: Double = 0, height: Double = 1000, infill: Infill = .balusters, location: Location = .gallery,
                fallHeight: Double = 2700, postSize: Double = 70, postSpacing: Double = 1200, balusterWidth: Double = 25,
                balusterGap: Double = 95, railWidth: Double = 70, railDepth: Double = 45) {
        self.path = path
        self.baseZ = baseZ
        self.height = height
        self.infill = infill
        self.location = location
        self.fallHeight = fallHeight
        self.postSize = postSize
        self.postSpacing = postSpacing
        self.balusterWidth = balusterWidth
        self.balusterGap = balusterGap
        self.railWidth = railWidth
        self.railDepth = railDepth
    }

    public var length: Double {
        guard path.count > 1 else { return 0 }
        return (1..<path.count).reduce(0) { $0 + path[$1].distance(to: path[$1 - 1]) }
    }

    /// Largest clear opening in the infill (mm). Glass leaves only the gap under it.
    public var largestOpening: Double {
        switch infill {
        case .balusters, .horizontalBars: balusterGap
        case .glass: 50
        case .framelessGlass: 10
        case .slatWall: 70
        }
    }

    /// Horizontal bars make the railing climbable (TEK17 § 12-15 (2) c).
    public var isClimbable: Bool { infill == .horizontalBars }
}

public enum RailingGenerator {
    public struct Output: Sendable {
        public var mesh: TriMesh
        public var posts: Int
        public var balusters: Int
        public var glassPanels: [(width: Double, height: Double)]
        public var snapPoints: [Vec3]
    }

    public static func generate(_ spec: RailingSpec) -> Output {
        var wood = TriMesh(), glass = TriMesh()
        var posts = 0, balusters = 0
        var panels: [(Double, Double)] = []
        var snaps: [Vec3] = []
        let z0 = spec.baseZ, h = spec.height
        func column(_ c: Vec2, _ dir: Vec2, _ a: Double, _ b: Double, _ zLow: Double, _ zHigh: Double, into m: inout TriMesh) {
            let n = dir.perpendicular
            let hu: Vec2 = dir * (a / 2), hv: Vec2 = n * (b / 2)
            let p0: Vec2 = c - hu - hv, p1: Vec2 = c + hu - hv, p2: Vec2 = c + hu + hv, p3: Vec2 = c - hu + hv
            m.append(TriMesh.extrude(Polygon2(outer: [p0, p1, p2, p3]).normalized(), on: Plane(origin: Vec3(0, 0, zLow), normal: .unitZ), height: zHigh - zLow))
        }
        /// A sloped beam from `p` to `q` whose top runs from `zp` to `zq`.
        func cap3D(_ p: Vec2, _ q: Vec2, _ zp: Double, _ zq: Double, _ w: Double, _ t: Double, into m: inout TriMesh) {
            let n = (q - p).normalized.perpendicular * (w / 2)
            let c: [Vec3] = [
                Vec3(p.x - n.x, p.y - n.y, zp - t), Vec3(q.x - n.x, q.y - n.y, zq - t),
                Vec3(q.x + n.x, q.y + n.y, zq - t), Vec3(p.x + n.x, p.y + n.y, zp - t),
                Vec3(p.x - n.x, p.y - n.y, zp), Vec3(q.x - n.x, q.y - n.y, zq),
                Vec3(q.x + n.x, q.y + n.y, zq), Vec3(p.x + n.x, p.y + n.y, zp),
            ]
            let mid = c.reduce(Vec3.zero, +) * (1.0 / 8)
            for f in [[0, 3, 2, 1], [4, 5, 6, 7], [0, 1, 5, 4], [1, 2, 6, 5], [2, 3, 7, 6], [3, 0, 4, 7]] {
                var nn = (c[f[1]] - c[f[0]]).cross(c[f[2]] - c[f[0]]).normalized
                var ff = f
                if nn.dot(c[f[0]] - mid) < 0 { nn = -nn; ff = f.reversed() }
                let base = UInt32(m.positions.count)
                m.positions += ff.map { c[$0] }
                m.normals += Array(repeating: nn, count: 4)
                m.indices += [base, base + 1, base + 2, base, base + 2, base + 3]
            }
        }
        guard spec.path.count >= 2 else { return Output(mesh: TriMesh(), posts: 0, balusters: 0, glassPanels: [], snapPoints: []) }
        if spec.infill == .slatWall {
            // Vertical slats 32 × 64 at 102 pitch from the floor to the full height (or the
            // rake), a hidden batten top and bottom; no posts. Cut slats carry a 80 × 45 cap.
            let cap = 45.0, capW = 80.0
            var d0 = 0.0
            for i in 0..<(spec.path.count - 1) {
                let a = spec.path[i], b = spec.path[i + 1]
                let len = a.distance(to: b)
                guard len > 1 else { continue }
                let dir = (b - a) / len
                let count = max(1, Int((len / 102).rounded(.up)))
                let step = len / Double(count)
                for k in 0..<count {
                    let s = step * (Double(k) + 0.5)
                    let top = spec.rakeHeight(at: d0 + s)
                    let cut = top < h - 1
                    column(a + dir * s, dir, 32, 64, z0, z0 + (cut ? top - cap + 10 : h), into: &wood)
                    balusters += 1
                }
                if spec.rake != nil {
                    // The cap follows the rake in short straight pieces, up to where the slats
                    // reach the full height (it dies into the first full-height slat).
                    // Straight pieces between the rake's knots (and where it meets the full
                    // height), so the cap reads as one line that bends only where it must.
                    var cuts: [Double] = [0, len]
                    let knots = spec.rake ?? []
                    for k in knots where k.x > d0 && k.x < d0 + len { cuts.append(k.x - d0) }
                    for i in 1..<max(1, knots.count) {
                        let p = knots[i - 1], q = knots[i]
                        guard (p.y - h) * (q.y - h) < 0 else { continue }
                        let x = p.x + (h - p.y) / (q.y - p.y) * (q.x - p.x)
                        if x > d0 && x < d0 + len { cuts.append(x - d0) }
                    }
                    cuts.sort()
                    // At the path's corners the pieces run on by half the cap's width (a lap).
                    let ext0 = i > 0 ? capW / 2 : 0, ext1 = i < spec.path.count - 2 ? capW / 2 : 0
                    for k in 1..<cuts.count where cuts[k] - cuts[k - 1] > 0.5 {
                        let s1 = cuts[k - 1], s2 = cuts[k]
                        let t1 = spec.rakeHeight(at: d0 + s1), t2 = spec.rakeHeight(at: d0 + s2)
                        guard t1 < h - 1 || t2 < h - 1 else { continue }
                        let e1 = k == 1 ? ext0 : 0, e2 = k == cuts.count - 1 ? ext1 : 0
                        let slope = (t2 - t1) / (s2 - s1)
                        cap3D(a + dir * (s1 - e1), a + dir * (s2 + e2), z0 + t1 - slope * e1, z0 + t2 + slope * e2, capW, cap, into: &wood)
                    }
                }
                snaps.append(Vec3(a.x, a.y, z0 + spec.rakeHeight(at: d0)))
                snaps.append(Vec3(b.x, b.y, z0 + spec.rakeHeight(at: d0 + len)))
                d0 += len
            }
            var mesh = TriMesh()
            mesh.append(wood, slot: 0)
            return Output(mesh: mesh, posts: 0, balusters: balusters, glassPanels: [], snapPoints: snaps)
        }
        if spec.infill == .framelessGlass {
            // Laminated panels (17.5 mm) up to 1.5 m wide with 10 mm joints, clamped in a
            // 60 mm base profile; no posts or rail.
            for i in 0..<(spec.path.count - 1) {
                let a = spec.path[i], b = spec.path[i + 1]
                let len = a.distance(to: b)
                guard len > 1 else { continue }
                let dir = (b - a) / len
                column((a + b) * 0.5, dir, len, 50, z0, z0 + 60, into: &wood)
                let count = max(1, Int((len / 1500).rounded(.up)))
                let w = (len - Double(count - 1) * 10) / Double(count)
                for k in 0..<count {
                    let s0 = Double(k) * (w + 10)
                    column(a + dir * (s0 + w / 2), dir, w, 17.5, z0 + 20, z0 + h, into: &glass)
                    panels.append((w, h - 20))
                }
                snaps.append(Vec3(a.x, a.y, z0 + h)); snaps.append(Vec3(b.x, b.y, z0 + h))
            }
            var mesh = TriMesh()
            mesh.append(wood, slot: 0)
            mesh.append(glass, slot: 1)
            return Output(mesh: mesh, posts: 0, balusters: 0, glassPanels: panels, snapPoints: snaps)
        }
        for i in 0..<(spec.path.count - 1) {
            let a = spec.path[i], b = spec.path[i + 1]
            let len = a.distance(to: b)
            guard len > 1 else { continue }
            let dir = (b - a) / len
            // Top rail.
            column((a + b) * 0.5, dir, len + spec.postSize, spec.railWidth, z0 + h - spec.railDepth, z0 + h, into: &wood)
            // Posts at both ends and at most postSpacing apart.
            let bays = max(1, Int((len / spec.postSpacing).rounded(.up)))
            let bay = len / Double(bays)
            for k in 0...bays where !(k == 0 && i > 0) {
                column(a + dir * (Double(k) * bay), dir, spec.postSize, spec.postSize, z0, z0 + h - spec.railDepth, into: &wood)
                posts += 1
            }
            for k in 0..<bays {
                let s0 = Double(k) * bay + spec.postSize / 2, s1 = Double(k + 1) * bay - spec.postSize / 2
                let clear = s1 - s0
                guard clear > 0 else { continue }
                switch spec.infill {
                case .balusters:
                    // Bottom rail 50 above the floor, balusters between the rails.
                    column(a + dir * ((s0 + s1) / 2), dir, clear, spec.balusterWidth, z0 + 50, z0 + 95, into: &wood)
                    let pitch = spec.balusterWidth + spec.balusterGap
                    let count = max(0, Int(((clear - spec.balusterGap) / pitch).rounded(.up)))
                    if count > 0 {
                        let gap = (clear - Double(count) * spec.balusterWidth) / Double(count + 1)
                        for j in 0..<count {
                            let s = s0 + gap * Double(j + 1) + spec.balusterWidth * (Double(j) + 0.5)
                            column(a + dir * s, dir, spec.balusterWidth, spec.balusterWidth, z0 + 95, z0 + h - spec.railDepth, into: &wood)
                            balusters += 1
                        }
                    }
                case .horizontalBars:
                    let pitch = spec.balusterWidth + spec.balusterGap
                    var zz = z0 + 50 + spec.balusterGap
                    while zz + spec.balusterWidth < z0 + h - spec.railDepth {
                        column(a + dir * ((s0 + s1) / 2), dir, clear, spec.balusterWidth, zz, zz + spec.balusterWidth, into: &wood)
                        balusters += 1
                        zz += pitch
                    }
                case .framelessGlass, .slatWall:
                    break   // handled above
                case .glass:
                    // Framed panes: a bottom rail under the glass, posts and the top rail around it.
                    column(a + dir * ((s0 + s1) / 2), dir, clear, spec.railWidth * 0.6, z0 + 30, z0 + 70, into: &wood)
                    let gz0 = z0 + 70, gz1 = z0 + h - spec.railDepth
                    column(a + dir * ((s0 + s1) / 2), dir, clear - 20, 12, gz0, gz1, into: &glass)
                    panels.append((clear - 20, gz1 - gz0))
                }
            }
            snaps.append(Vec3(a.x, a.y, z0 + h)); snaps.append(Vec3(b.x, b.y, z0 + h))
        }
        var mesh = TriMesh()
        mesh.append(wood, slot: 0)
        mesh.append(glass, slot: 1)
        return Output(mesh: mesh, posts: posts, balusters: balusters, glassPanels: panels, snapPoints: snaps)
    }
}

/// Skirting boards (gulvlister) along a room perimeter or any polyline, on the inside face.
public struct SkirtingSpec: Codable, Sendable, Equatable, Hashable {
    public var path: [Vec2]
    public var closed: Bool
    public var baseZ: Double
    public var height: Double
    public var thickness: Double
    /// Gaps along the path (door openings): distance from the path start and width.
    public var gaps: [Vec2]
    public var material: String

    public init(path: [Vec2], closed: Bool = true, baseZ: Double = 0, height: Double = 58, thickness: Double = 12,
                gaps: [Vec2] = [], material: String = "Gulvlist eik 12×58") {
        self.path = path
        self.closed = closed
        self.baseZ = baseZ
        self.height = height
        self.thickness = thickness
        self.gaps = gaps
        self.material = material
    }

    var ring: [Vec2] { closed && path.count > 2 ? path + [path[0]] : path }

    /// Straight runs after the gaps are taken out, as (start, end) plan points.
    public var runs: [(Vec2, Vec2)] {
        var out: [(Vec2, Vec2)] = []
        let pts = ring
        guard pts.count >= 2 else { return [] }
        var s0 = 0.0
        for i in 0..<(pts.count - 1) {
            let a = pts[i], b = pts[i + 1]
            let len = a.distance(to: b)
            guard len > 1 else { continue }
            let dir = (b - a) / len
            // Subtract gaps that fall on this segment.
            var pieces: [(Double, Double)] = [(0, len)]
            for g in gaps {
                let g0 = g.x - s0, g1 = g.x + g.y - s0
                pieces = pieces.flatMap { p -> [(Double, Double)] in
                    if g1 <= p.0 || g0 >= p.1 { return [p] }
                    var r: [(Double, Double)] = []
                    if g0 > p.0 { r.append((p.0, g0)) }
                    if g1 < p.1 { r.append((g1, p.1)) }
                    return r
                }
            }
            for p in pieces where p.1 - p.0 > 20 { out.append((a + dir * p.0, a + dir * p.1)) }
            s0 += len
        }
        return out
    }

    public var length: Double { runs.reduce(0) { $0 + $1.0.distance(to: $1.1) } }
}

public enum SkirtingGenerator {
    /// The board stands on the room side of the path: left of the direction of travel for an
    /// anticlockwise room outline.
    public static func mesh(_ spec: SkirtingSpec) -> TriMesh {
        var m = TriMesh()
        for (a, b) in spec.runs {
            let dir = (b - a).normalized, n = dir.perpendicular
            let off: Vec2 = n * spec.thickness
            let poly = Polygon2(outer: [a, b, b + off, a + off]).normalized()
            m.append(TriMesh.extrude(poly, on: Plane(origin: Vec3(0, 0, spec.baseZ), normal: .unitZ), height: spec.height))
        }
        return m
    }

    public static func snapPoints(_ spec: SkirtingSpec) -> [Vec3] {
        spec.runs.flatMap { [Vec3($0.0.x, $0.0.y, spec.baseZ + spec.height), Vec3($0.1.x, $0.1.y, spec.baseZ + spec.height)] }
    }
}
