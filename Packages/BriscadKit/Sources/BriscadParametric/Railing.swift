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
        guard spec.path.count >= 2 else { return Output(mesh: TriMesh(), posts: 0, balusters: 0, glassPanels: [], snapPoints: []) }
        if spec.infill == .slatWall {
            // Vertical slats 32 × 64 at 102 pitch from the floor to the full height, a hidden
            // batten top and bottom; no posts or rail.
            for i in 0..<(spec.path.count - 1) {
                let a = spec.path[i], b = spec.path[i + 1]
                let len = a.distance(to: b)
                guard len > 1 else { continue }
                let dir = (b - a) / len
                let count = max(1, Int((len / 102).rounded(.up)))
                let step = len / Double(count)
                for k in 0..<count {
                    column(a + dir * (step * (Double(k) + 0.5)), dir, 32, 64, z0, z0 + h, into: &wood)
                    balusters += 1
                }
                snaps.append(Vec3(a.x, a.y, z0 + h)); snaps.append(Vec3(b.x, b.y, z0 + h))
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
