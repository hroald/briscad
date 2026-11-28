import BriscadCore
import BriscadGeometry
import Foundation

/// A staircase: straight, L-shaped (quarter landing) or U-shaped (half landing).
/// The first flight starts at `origin` and climbs along `direction`; later flights turn
/// `turnsLeft` or right. Dimensions in mm, local to the owning entity.
public struct StairSpec: Codable, Sendable, Equatable, Hashable {
    public enum Kind: String, Codable, Sendable, CaseIterable, Identifiable {
        case straight, lShaped, uShaped, lShapedWinder, uShapedWinder, spiral
        public var id: String { rawValue }
        public var title: String {
            switch self {
            case .straight: "Rett"
            case .lShaped: "L-trapp (repos)"
            case .uShaped: "U-trapp (repos)"
            case .lShapedWinder: "L-trapp (svingt)"
            case .uShapedWinder: "U-trapp (svingt)"
            case .spiral: "Spindeltrapp"
            }
        }
    }

    public var kind: Kind
    public var origin: Vec2
    /// Direction of the first flight, radians (0 = +x).
    public var direction: Double
    public var turnsLeft: Bool
    public var baseZ: Double
    /// Floor-to-floor height the stair must climb.
    public var totalRise: Double
    public var width: Double
    /// Number of risers; nil lets the solver choose.
    public var riserCount: Int?
    /// Going (inntrinn, horizontal step depth); nil lets the solver choose.
    public var going: Double?
    /// Steps in the first flight for L and U stairs; nil splits evenly.
    public var firstFlightSteps: Int?
    public var nosing: Double
    public var treadThickness: Double
    public var closedRisers: Bool
    public var stringerThickness: Double
    public var stringerDepth: Double
    /// Handrail on the left / right side (seen climbing).
    public var handrailLeft: Bool
    public var handrailRight: Bool
    public var handrailHeight: Double
    /// Winder stairs: how many treads turn (≥ 3). More than three gives balanced
    /// winders whose rotation spreads into the flights.
    public var winderCount: Int
    /// Winder stairs: distance of the walking line from the inner edge; the turning treads
    /// keep the going along it. 0 makes the edges radiate from the corner.
    public var walkingLineOffset: Double
    /// Half-turn winder stairs: open core between the two flights (its width across).
    public var flightGap: Double
    /// Spiral stairs: diameter of the central column; `origin` is its centre, `direction`
    /// the angle of the first tread's leading edge, `turnsLeft` climbs anticlockwise.
    public var spiralCoreDiameter: Double
    /// Balusters (spiler) under the handrails at `balusterGap` clear spacing.
    public var balusters: Bool
    public var balusterWidth: Double
    public var balusterGap: Double
    /// Plan outlines (stair-local) of walls, shelves and tall cabinets standing beside the
    /// stair; no balusters or posts are placed where one of these already guards the side.
    public var guards: [[Vec2]]
    /// The left handrail's plan line (same frame as the treads), where it is fixed to a guard
    /// beside the stair (a slat wall) instead of following the treads' edge: it then turns
    /// the guard's corners with it. Heights still follow the nosing line.
    public var leftRailPath: [Vec2]?
    /// How the flights are carried: closed stringers (vangetrapp, side boards above the
    /// treads' ends), cut stringers (sagtannvange: under the treads, stepped), a centre stringer
    /// (sentralvange) or none (treads carried by walls).
    public enum StringerStyle: String, Codable, Sendable, CaseIterable, Identifiable {
        case closed, cut, centre, none
        public var id: String { rawValue }
        public var title: String {
            switch self {
            case .closed: "Lukket vange"
            case .cut: "Sagtannvange"
            case .centre: "Sentralvange"
            case .none: "Uten vange (veggfestet)"
            }
        }
    }
    public var stringerStyle: StringerStyle
    /// Glass panels under the handrail on open sides instead of balusters.
    public var glassBalustrade: Bool
    /// A screen of vertical slats on open sides, from the floor up to the handrail top
    /// (spilevegg): 32 × 64 slats with 70 mm gaps; closes the space under the stair too.
    public var slatScreen: Bool
    /// Width of the flight after the turn when it differs from the first (L and U stairs);
    /// it grows on the outer side, away from the turn.
    public var secondFlightWidth: Double?
    /// Sides (seen climbing) that run along a wall: the handrail is wall-mounted there, with
    /// no posts or balusters.
    public var wallLeft: Bool
    public var wallRight: Bool
    /// Heavier newel posts (90 × 90) at the ends of each flight instead of 40 × 40 posts.
    public var newelPosts: Bool
    /// Draws the required free-height volume above the treads (translucent, material slot 3).
    public var showHeadroom: Bool
    public var headroomClearance: Double

    public init(kind: Kind = .straight, origin: Vec2 = .zero, direction: Double = 0, turnsLeft: Bool = false,
                baseZ: Double = 0, totalRise: Double = 2700, width: Double = 900, riserCount: Int? = nil, going: Double? = nil,
                firstFlightSteps: Int? = nil, nosing: Double = 25, treadThickness: Double = 40, closedRisers: Bool = true,
                stringerThickness: Double = 45, stringerDepth: Double = 280, handrailLeft: Bool = false, handrailRight: Bool = true,
                handrailHeight: Double = 900, winderCount: Int = 3, walkingLineOffset: Double = 300, flightGap: Double = 0,
                spiralCoreDiameter: Double = 200, balusters: Bool = false, balusterWidth: Double = 25, balusterGap: Double = 95,
                newelPosts: Bool = false, showHeadroom: Bool = false, headroomClearance: Double = 2000,
                wallLeft: Bool = false, wallRight: Bool = false, secondFlightWidth: Double? = nil, guards: [[Vec2]] = [],
                stringerStyle: StringerStyle = .closed, glassBalustrade: Bool = false, slatScreen: Bool = false) {
        self.slatScreen = slatScreen
        self.stringerStyle = stringerStyle
        self.glassBalustrade = glassBalustrade
        self.guards = guards
        self.secondFlightWidth = secondFlightWidth
        self.wallLeft = wallLeft
        self.wallRight = wallRight
        self.kind = kind
        self.origin = origin
        self.direction = direction
        self.turnsLeft = turnsLeft
        self.baseZ = baseZ
        self.totalRise = totalRise
        self.width = width
        self.riserCount = riserCount
        self.going = going
        self.firstFlightSteps = firstFlightSteps
        self.nosing = nosing
        self.treadThickness = treadThickness
        self.closedRisers = closedRisers
        self.stringerThickness = stringerThickness
        self.stringerDepth = stringerDepth
        self.handrailLeft = handrailLeft
        self.handrailRight = handrailRight
        self.handrailHeight = handrailHeight
        self.winderCount = max(3, winderCount)
        self.walkingLineOffset = max(0, walkingLineOffset)
        self.flightGap = max(0, flightGap)
        self.spiralCoreDiameter = max(40, spiralCoreDiameter)
        self.balusters = balusters
        self.balusterWidth = max(10, balusterWidth)
        self.balusterGap = max(10, balusterGap)
        self.newelPosts = newelPosts
        self.showHeadroom = showHeadroom
        self.headroomClearance = headroomClearance
    }

    private enum CodingKeys: String, CodingKey {
        case kind, origin, direction, turnsLeft, baseZ, totalRise, width, riserCount, going, firstFlightSteps, nosing
        case treadThickness, closedRisers, stringerThickness, stringerDepth, handrailLeft, handrailRight, handrailHeight
        case winderCount, walkingLineOffset, flightGap
        case spiralCoreDiameter, balusters, balusterWidth, balusterGap, newelPosts, showHeadroom, headroomClearance
        case wallLeft, wallRight, secondFlightWidth, guards, leftRailPath, stringerStyle, glassBalustrade, slatScreen
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kind = try c.decode(Kind.self, forKey: .kind)
        origin = try c.decode(Vec2.self, forKey: .origin)
        direction = try c.decode(Double.self, forKey: .direction)
        turnsLeft = try c.decode(Bool.self, forKey: .turnsLeft)
        baseZ = try c.decode(Double.self, forKey: .baseZ)
        totalRise = try c.decode(Double.self, forKey: .totalRise)
        width = try c.decode(Double.self, forKey: .width)
        riserCount = try c.decodeIfPresent(Int.self, forKey: .riserCount)
        going = try c.decodeIfPresent(Double.self, forKey: .going)
        firstFlightSteps = try c.decodeIfPresent(Int.self, forKey: .firstFlightSteps)
        nosing = try c.decode(Double.self, forKey: .nosing)
        treadThickness = try c.decode(Double.self, forKey: .treadThickness)
        closedRisers = try c.decode(Bool.self, forKey: .closedRisers)
        stringerThickness = try c.decode(Double.self, forKey: .stringerThickness)
        stringerDepth = try c.decode(Double.self, forKey: .stringerDepth)
        handrailLeft = try c.decode(Bool.self, forKey: .handrailLeft)
        handrailRight = try c.decode(Bool.self, forKey: .handrailRight)
        handrailHeight = try c.decode(Double.self, forKey: .handrailHeight)
        winderCount = max(3, try c.decodeIfPresent(Int.self, forKey: .winderCount) ?? 3)
        walkingLineOffset = try c.decodeIfPresent(Double.self, forKey: .walkingLineOffset) ?? 300
        flightGap = try c.decodeIfPresent(Double.self, forKey: .flightGap) ?? 0
        spiralCoreDiameter = try c.decodeIfPresent(Double.self, forKey: .spiralCoreDiameter) ?? 200
        balusters = try c.decodeIfPresent(Bool.self, forKey: .balusters) ?? false
        balusterWidth = try c.decodeIfPresent(Double.self, forKey: .balusterWidth) ?? 25
        balusterGap = try c.decodeIfPresent(Double.self, forKey: .balusterGap) ?? 95
        newelPosts = try c.decodeIfPresent(Bool.self, forKey: .newelPosts) ?? false
        showHeadroom = try c.decodeIfPresent(Bool.self, forKey: .showHeadroom) ?? false
        headroomClearance = try c.decodeIfPresent(Double.self, forKey: .headroomClearance) ?? 2000
        wallLeft = try c.decodeIfPresent(Bool.self, forKey: .wallLeft) ?? false
        wallRight = try c.decodeIfPresent(Bool.self, forKey: .wallRight) ?? false
        secondFlightWidth = try c.decodeIfPresent(Double.self, forKey: .secondFlightWidth)
        guards = try c.decodeIfPresent([[Vec2]].self, forKey: .guards) ?? []
        leftRailPath = try c.decodeIfPresent([Vec2].self, forKey: .leftRailPath)
        stringerStyle = try c.decodeIfPresent(StringerStyle.self, forKey: .stringerStyle) ?? .closed
        glassBalustrade = try c.decodeIfPresent(Bool.self, forKey: .glassBalustrade) ?? false
        slatScreen = try c.decodeIfPresent(Bool.self, forKey: .slatScreen) ?? false
    }

    /// Resolved step geometry.
    public struct Solution: Sendable, Equatable {
        public var risers: Int
        public var riserHeight: Double
        public var going: Double
        public var angleDegrees: Double
        /// 2 × opptrinn + inntrinn (trappeformelen).
        public var formula: Double
        public var flightSteps: [Int]
    }

    /// Chooses riser count and going. Targets riser ≈ 175 mm and 2R + G ≈ 630 mm,
    /// keeping the going at least 250 mm (TEK17 main stair guidance, indicative).
    public func solve() -> Solution {
        let n = max(2, riserCount ?? Int((totalRise / 175).rounded()))
        let r = totalRise / Double(n)
        let g = going ?? min(max(630 - 2 * r, 250), 320)
        let steps = n - 1  // treads; the top riser lands on the floor
        var flights: [Int]
        switch kind {
        case .straight, .spiral:
            flights = [steps]
        case .lShaped, .uShaped:
            // The landing takes one riser of its own.
            let treads = max(2, steps - 1)
            let first = min(max(firstFlightSteps ?? treads / 2, 1), treads - 1)
            flights = [first, treads - first]
        case .lShapedWinder, .uShapedWinder:
            // The turning treads replace the landing (each is a riser).
            let treads = max(2, steps - winderCount)
            let first = min(max(firstFlightSteps ?? treads / 2, 1), treads - 1)
            flights = [first, treads - first]
        }
        return Solution(risers: n, riserHeight: r, going: g, angleDegrees: atan2(r, g) * 180 / .pi,
                        formula: 2 * r + g, flightSteps: flights)
    }
}

public enum StairGenerator {
    public struct Output: Sendable {
        public var mesh: TriMesh
        public var solution: StairSpec.Solution
        public var snapPoints: [Vec3]
        /// Plan footprint (local XY) of flights and landings.
        public var footprint: [Polygon2]
        /// Total horizontal run along the walking line.
        public var run: Double
        public var handrailLength: Double
        /// Every walking surface (tread, winder, landing) with the height of its top.
        public var treads: [Tread] = []
        public var balusterCount: Int = 0
        public var postCount: Int = 0
    }

    public struct Tread: Sendable, Equatable {
        public var polygon: Polygon2
        public var top: Double
    }

    public static func generate(_ spec: StairSpec) -> Output {
        let sol = spec.solve()
        var mesh = TriMesh()
        var snaps: [Vec3] = []
        var footprint: [Polygon2] = []
        let w = spec.width
        let t = spec.treadThickness

        // Flight frame: u along the climb, v across (left is +v when climbing).
        struct Frame {
            var origin: Vec2
            var dir: Vec2
            var left: Vec2 { dir.perpendicular }
            func point(_ u: Double, _ v: Double) -> Vec2 { origin + dir * u + left * v }
        }
        func box(_ frame: Frame, u0: Double, u1: Double, v0: Double, v1: Double, z0: Double, z1: Double, part: String? = nil, stock: String = "",
                 into target: UnsafeMutablePointer<TriMesh>? = nil) {
            let corners = [frame.point(u0, v0), frame.point(u1, v0), frame.point(u1, v1), frame.point(u0, v1)]
            let poly = Polygon2(outer: corners).normalized()
            let piece = TriMesh.extrude(poly, on: Plane(origin: Vec3(0, 0, z0), normal: .unitZ), height: z1 - z0)
            if let target { target.pointee.append(piece); return }
            if let part {
                let dims = [u1 - u0, v1 - v0, z1 - z0].sorted(by: >)
                mesh.appendPart(piece, name: part, length: dims[0], width: dims[1], thickness: dims[2], material: stock)
            } else {
                mesh.append(piece)
            }
        }
        /// A polygon piece (winder tread) as a part: its size along its longest edge.
        func appendPolygonPart(_ piece: TriMesh, _ ring: [Vec2], name: String, thickness: Double, stock: String) {
            var best = (0.0, Vec2(1, 0))
            for i in ring.indices {
                let d = ring[(i + 1) % ring.count] - ring[i]
                if d.length > best.0 { best = (d.length, d / d.length) }
            }
            let u = best.1, v = u.perpendicular
            let us = ring.map { $0.dot(u) }, vs = ring.map { $0.dot(v) }
            let a = (us.max()! - us.min()!), b = (vs.max()! - vs.min()!)
            mesh.appendPart(piece, name: name, length: max(a, b), width: min(a, b), thickness: thickness, material: stock)
        }
        var treadNo = 0, riserNo = 0

        var railMesh = TriMesh()   // handrails and posts, material slot 2
        func railBox(_ frame: Frame, u0: Double, u1: Double, v0: Double, v1: Double, z0: Double, z1: Double) {
            let corners = [frame.point(u0, v0), frame.point(u1, v0), frame.point(u1, v1), frame.point(u0, v1)]
            let poly = Polygon2(outer: corners).normalized()
            railMesh.append(TriMesh.extrude(poly, on: Plane(origin: Vec3(0, 0, z0), normal: .unitZ), height: z1 - z0))
        }
        var treads: [Tread] = []
        var balusterCount = 0, postCount = 0
        let post = spec.newelPosts ? 90.0 : 40.0
        let guardPolys = spec.guards.filter { $0.count >= 3 }.map { Polygon2(outer: $0).normalized() }
        /// True where a wall or tall fitting stands right beside this plan point.
        func guarded(_ p: Vec2) -> Bool { guardPolys.contains { $0.contains(p) || $0.distanceToBoundary(p) <= 200 } }
        /// Balusters between two plan points; heights interpolate along the run (0…1).
        func balusterRow(_ a: Vec2, _ b: Vec2, base: (Double) -> Double, rail: (Double) -> Double) {
            guard spec.balusters else { return }
            let d = b - a, len = d.length
            guard len > spec.balusterWidth else { return }
            let pitch = spec.balusterWidth + spec.balusterGap
            let count = max(1, Int((len / pitch).rounded(.up)))
            let step = len / Double(count)
            let dir = d / len, n = dir.perpendicular
            let bw = spec.balusterWidth
            for i in 0..<count {
                let s = (Double(i) + 0.5) * step / len
                let c = a + d * s
                let z0 = base(s), z1 = rail(s)
                guard z1 - z0 > 50, !guarded(c) else { continue }
                let hu: Vec2 = dir * (bw / 2), hv: Vec2 = n * (bw / 2)
                let p0: Vec2 = c - hu - hv, p1: Vec2 = c + hu - hv, p2: Vec2 = c + hu + hv, p3: Vec2 = c - hu + hv
                let ring: [Vec2] = [p0, p1, p2, p3]
                balusterCount += 1
                railMesh.appendPart(TriMesh.extrude(Polygon2(outer: ring).normalized(), on: Plane(origin: Vec3(0, 0, z0), normal: .unitZ), height: z1 - z0),
                                    name: "Spile \(balusterCount)", length: z1 - z0, width: bw, thickness: bw, material: "Spiler \(Int(bw))×\(Int(bw))")
            }
        }
        /// Handrail polylines per side (seen climbing): plan point, tread top below it.
        var railLeft: [(Vec2, Double)] = [], railRight: [(Vec2, Double)] = []
        func railPoint(left: Bool, _ p: Vec2, top: Double) {
            if left {
                if let last = railLeft.last, last.0.distance(to: p) < 5 { return }
                railLeft.append((p, top))
            } else {
                if let last = railRight.last, last.0.distance(to: p) < 5 { return }
                railRight.append((p, top))
            }
        }
        var frame = Frame(origin: spec.origin, dir: Vec2(cos(spec.direction), sin(spec.direction)))
        var z = spec.baseZ
        var run = 0.0
        var handrail = 0.0
        let g = sol.going, r = sol.riserHeight

        /// Extra width of the second flight (on its outer side).
        let extra = max(0, (spec.secondFlightWidth ?? spec.width) - spec.width)
        func flight(_ steps: Int, width flightWidth: Double? = nil, isLastFlight: Bool = false) {
            let w = flightWidth ?? w
            let length = Double(steps) * g
            for i in 0..<steps {
                let u0 = Double(i) * g, u1 = u0 + g + spec.nosing
                let top = z + Double(i + 1) * r
                treadNo += 1
                box(frame, u0: u0 - spec.nosing, u1: u1 - spec.nosing, v0: 0, v1: w, z0: top - t, z1: top,
                    part: "Inntrinn \(treadNo)", stock: "Eik limt \(Int(t)) mm")
                if spec.closedRisers {
                    riserNo += 1
                    box(frame, u0: u0, u1: u0 + 20, v0: 0, v1: w, z0: top - r, z1: top - t, part: "Opptrinn \(riserNo)", stock: "Opptrinn 20 mm")
                }
                treads.append(Tread(polygon: Polygon2(outer: [frame.point(u0 - spec.nosing, 0), frame.point(u1 - spec.nosing, 0), frame.point(u1 - spec.nosing, w), frame.point(u0 - spec.nosing, w)]).normalized(), top: top))
                snaps.append(Vec3(frame.point(u0, 0).x, frame.point(u0, 0).y, top))
                snaps.append(Vec3(frame.point(u0, w).x, frame.point(u0, w).y, top))
            }
            // Stringers. Closed: a parallelogram on each side reaching above the nosing line.
            // Cut: stepped blocks under each tread's ends. Centre: one beam under the middle.
            if spec.stringerStyle == .cut || spec.stringerStyle == .centre {
                let sides: [Double] = spec.stringerStyle == .cut ? [0, w - spec.stringerThickness] : [w / 2 - 40]
                let beam = spec.stringerStyle == .cut ? spec.stringerThickness : 80.0
                for (k, side) in sides.enumerated() {
                    var beamMesh = TriMesh()
                    for i in 0..<steps {
                        let u0 = Double(i) * g, top = z + Double(i + 1) * r
                        let below = spec.stringerStyle == .cut ? r + 120 : r + 160
                        box(frame, u0: u0, u1: u0 + g, v0: side, v1: side + beam, z0: top - t - below, z1: top - t, into: &beamMesh)
                    }
                    // One stringer per side, cut from a board along the pitch.
                    let run = Double(steps) * g, rise = Double(steps) * r
                    let below = spec.stringerStyle == .cut ? r + 120 : r + 160
                    let name = spec.stringerStyle == .centre ? "Midtvange" : (k == 0 ? "Vange høyre" : "Vange venstre")
                    mesh.appendPart(beamMesh, name: name, length: (run * run + rise * rise).squareRoot() + g, width: below * g / (g * g + r * r).squareRoot() + r,
                                    thickness: beam, material: "Vange limtre/LVL \(Int(beam)) mm")
                }
            }
            for side in spec.stringerStyle == .closed ? [0.0, w - spec.stringerThickness] : [] {
                let p0 = frame.point(0, side), p1 = frame.point(length, side)
                let zb0 = z - spec.stringerDepth + r, zt0 = z + r + t
                let zb1 = zb0 + Double(steps) * r, zt1 = zt0 + Double(steps) * r
                let sidePoly = [Vec3(p0.x, p0.y, zb0), Vec3(p1.x, p1.y, zb1), Vec3(p1.x, p1.y, zt1), Vec3(p0.x, p0.y, zt0)]
                let plane = Plane(origin: sidePoly[0], normal: Vec3(frame.left.x, frame.left.y, 0))
                let poly2 = Polygon2(outer: sidePoly.map { plane.to2D($0) }).normalized()
                mesh.appendPart(TriMesh.extrude(poly2, on: plane, height: spec.stringerThickness), name: side == 0 ? "Vange høyre" : "Vange venstre",
                                length: (length * length + Double(steps * steps) * r * r).squareRoot(), width: spec.stringerDepth,
                                thickness: spec.stringerThickness, material: "Vange limtre/LVL \(Int(spec.stringerThickness)) mm")
            }
            // Handrail points: one per tread front, 40 mm in from each edge; the next part of
            // the stair carries on from where this flight ends (the last flight closes it).
            for i in 0..<steps {
                let u = Double(i) * g
                railPoint(left: true, frame.point(u, w - 40), top: z + Double(i + 1) * r)
                railPoint(left: false, frame.point(u, 40), top: z + Double(i + 1) * r)
            }
            if isLastFlight {
                railPoint(left: true, frame.point(length, w - 40), top: z + Double(steps + 1) * r)
                railPoint(left: false, frame.point(length, 40), top: z + Double(steps + 1) * r)
            }
            footprint.append(Polygon2(outer: [frame.point(0, 0), frame.point(length, 0), frame.point(length, w), frame.point(0, w)]).normalized())
            z += Double(steps) * r
            run += length
            frame.origin = frame.point(length, 0)
        }

        /// Landing at the current height, then turn the frame 90° (quarter) or 180° (half).
        func landing(turnLeft: Bool, half: Bool) {
            let depth = w
            let span = half ? 2 * w : w
            // The landing spans across from the flight's right edge (v = 0) when turning
            // right, or from the left edge (v = w) when turning left.
            let vLow = turnLeft ? 0 : w - span
            let corners = [frame.point(0, vLow), frame.point(depth, vLow), frame.point(depth, vLow + span), frame.point(0, vLow + span)]
            let poly = Polygon2(outer: corners).normalized()
            let top = z + r
            // Handrail round the landing: inner corner(s) and outer corner(s), in left-turn
            // terms (v to the left) and mirrored for a right turn.
            func lv(_ v: Double) -> Double { turnLeft ? v : w - v }
            if half {
                railPoint(left: turnLeft, frame.point(40, lv(w - 40)), top: top)
                railPoint(left: turnLeft, frame.point(40, lv(w + 40)), top: top)
                railPoint(left: !turnLeft, frame.point(depth - 40, lv(40)), top: top)
                railPoint(left: !turnLeft, frame.point(depth - 40, lv(2 * w - 40)), top: top)
            } else {
                railPoint(left: turnLeft, frame.point(40, lv(w - 40)), top: top)
                railPoint(left: !turnLeft, frame.point(depth - 40, lv(40)), top: top)
            }
            mesh.append(TriMesh.extrude(poly, on: Plane(origin: Vec3(0, 0, top - 200), normal: .unitZ), height: 200))
            footprint.append(poly)
            treads.append(Tread(polygon: poly, top: top))
            z = top
            run += depth
            let left = frame.left
            if half {
                // Return flight beside the first one, starting at the landing's near edge.
                // Its right edge (v = 0 when climbing back) is the landing's far side.
                let newOrigin = turnLeft ? frame.point(0, 2 * w) : frame.point(0, -w)
                frame = Frame(origin: newOrigin, dir: -frame.dir)
            } else if turnLeft {
                // Turn left: the next flight leaves the landing's far-left corner.
                frame = Frame(origin: frame.point(depth, w), dir: left)
            } else {
                // Turn right: the next flight leaves the landing's near-right corner.
                frame = Frame(origin: frame.point(0, 0), dir: -left)
            }
        }

        /// Winder treads turning 90° (quarter) or 180° (half) about the inner corner, or the
        /// core between the flights. `winderCount` treads rotate evenly in angle; each riser
        /// line passes through the point where the walking line (straight in the flights, an
        /// arc through the turn) has advanced one going. The turning set is centred on the
        /// turn, so it reaches into the flights when there are more treads than the arc needs.
        /// Built for a left turn in (U along the first flight, V to its left) with the turn
        /// region starting at U = 0 and the inner corner at (0, w); right turns mirror V.
        func winders(turnLeft: Bool, halfTurn: Bool) {
            let k = max(3, spec.winderCount)
            let left = frame.left
            let gap = halfTurn ? max(0, spec.flightGap) : 0
            let total = halfTurn ? Double.pi : Double.pi / 2
            // Arc about the inner corner (quarter) or the core's near-edge centre (half).
            let centre = halfTurn ? Vec2(0, w + gap / 2) : Vec2(0, w)
            // Keep the walking line inside the turn region and the arc shorter than the turning set.
            var wl = min(max(0, spec.walkingLineOffset), w - 50)
            var radius = wl + gap / 2
            if halfTurn { radius = min(radius, w - 50); wl = radius - gap / 2 }
            let maxArc = Double(k) * g - 1
            if radius * total > maxArc { radius = maxArc / total; wl = radius - gap / 2 }
            let arcHalf = radius * total / 2
            let uTurn = Double(k) * g / 2 - arcHalf          // turn region starts this far past edge 0
            let far = w                                      // turn region depth beyond the corner line
            let inner: [Vec2] = halfTurn
                ? [Vec2(-1e6, w), Vec2(0, w), Vec2(0, w + gap), Vec2(-1e6, w + gap)]
                : [Vec2(-1e6, w), Vec2(0, w), Vec2(0, 1e6)]
            let outer: [Vec2] = halfTurn
                ? [Vec2(-1e6, 0), Vec2(far, 0), Vec2(far, 2 * w + gap + extra), Vec2(-1e6, 2 * w + gap + extra)]
                : [Vec2(-1e6, 0), Vec2(far, 0), Vec2(far, 1e6)]
            func real(_ q: Vec2) -> Vec2 { frame.point(q.x + uTurn, turnLeft ? q.y : w - q.y) }
            let endDir = halfTurn ? Vec2(-1, 0) : Vec2(0, 1)
            let arcEnd = centre + Vec2(cos(-Double.pi / 2 + total), sin(-Double.pi / 2 + total)) * radius
            /// Walking-line point at distance s from the arc's middle.
            func walk(_ s: Double) -> Vec2 {
                if s < -arcHalf { return Vec2(s + arcHalf, w - wl) }
                if s > arcHalf { return arcEnd + endDir * (s - arcHalf) }
                let fraction: Double = (s + arcHalf) / max(2 * arcHalf, 1e-9)
                let phi: Double = -Double.pi / 2 + fraction * total
                return centre + Vec2(cos(phi), sin(phi)) * radius
            }
            /// Arc-length parameter along a polyline and the nearest crossing of a line with it.
            func cumulative(_ poly: [Vec2]) -> [Double] {
                var out = [0.0]
                for i in 1..<poly.count { out.append(out[i - 1] + poly[i].distance(to: poly[i - 1])) }
                return out
            }
            let innerCum = cumulative(inner), outerCum = cumulative(outer)
            func cross(_ p: Vec2, _ e: Vec2, _ poly: [Vec2], _ cum: [Double]) -> (Vec2, Double)? {
                var best: (Vec2, Double, Double)? = nil
                for i in 0..<(poly.count - 1) {
                    let a = poly[i], seg = poly[i + 1] - a
                    let denom = e.cross(seg)
                    guard abs(denom) > 1e-12 else { continue }
                    let t = (a - p).cross(seg) / denom
                    let u = (a - p).cross(e) / denom
                    guard u >= -1e-9, u <= 1 + 1e-9 else { continue }
                    if best == nil || abs(t) < abs(best!.2) { best = (a + seg * u, cum[i] + seg.length * u, t) }
                }
                return best.map { ($0.0, $0.1) }
            }
            struct Edge { var inner: Vec2; var outer: Vec2; var tIn: Double; var tOut: Double }
            func edge(_ j: Int) -> Edge {
                let s = (Double(j) - Double(k) / 2) * g
                let theta = total * Double(j) / Double(k)
                let p = walk(s)
                let e = Vec2(-sin(theta), cos(theta))
                let i = cross(p, e, inner, innerCum) ?? (Vec2(0, w), innerCum[1])
                let o = cross(p, e, outer, outerCum) ?? (Vec2(far, 0), outerCum[1])
                return Edge(inner: i.0, outer: o.0, tIn: i.1, tOut: o.1)
            }
            let edges = (0...k).map(edge)
            let railInner = turnLeft ? spec.handrailLeft : spec.handrailRight
            let railOuter = turnLeft ? spec.handrailRight : spec.handrailLeft
            for j in 0..<k {
                let a = edges[j], b = edges[j + 1]
                var ring = [a.inner, a.outer]
                for (i, c) in outerCum.enumerated() where c > a.tOut && c < b.tOut { ring.append(outer[i]) }
                ring += [b.outer, b.inner]
                for (i, c) in innerCum.enumerated().reversed() where c > a.tIn && c < b.tIn { ring.append(inner[i]) }
                let top = z + Double(j + 1) * r
                let worldRing = ring.map(real)
                var poly = Polygon2(outer: worldRing).normalized()
                var unique: [Vec2] = []
                for q in poly.outer where !unique.contains(where: { $0.isApproximately(q) }) { unique.append(q) }
                poly = Polygon2(outer: unique).normalized()
                guard poly.outer.count >= 3, poly.area > 1 else { continue }
                treadNo += 1
                appendPolygonPart(TriMesh.extrude(poly, on: Plane(origin: Vec3(0, 0, top - t), normal: .unitZ), height: t), poly.outer,
                                  name: "Svingtrinn \(treadNo)", thickness: t, stock: "Eik limt \(Int(t)) mm")
                if spec.closedRisers {
                    let p0 = real(a.inner), p1 = real(a.outer)
                    let n2 = (p1 - p0).perpendicular
                    guard n2.length > 1e-9 else { continue }
                    let plane = Plane(origin: Vec3(p0.x, p0.y, top - r), normal: Vec3(n2.normalized.x, n2.normalized.y, 0))
                    let quad = [Vec3(p0.x, p0.y, top - r), Vec3(p1.x, p1.y, top - r), Vec3(p1.x, p1.y, top - t), Vec3(p0.x, p0.y, top - t)]
                    riserNo += 1
                    mesh.appendPart(TriMesh.extrude(Polygon2(outer: quad.map { plane.to2D($0) }).normalized(), on: plane, height: 20),
                                    name: "Opptrinn \(riserNo)", length: p0.distance(to: p1), width: r - t, thickness: 20, material: "Opptrinn 20 mm")
                }
                footprint.append(poly)
                treads.append(Tread(polygon: poly, top: top))
                for p in worldRing { snaps.append(Vec3(p.x, p.y, top)) }
            }
            // Stringers round the turn, carrying the turning treads' ends: along the inner
            // boundary (round the core) and the outer one, rising with the nosing line. Closed:
            // a board from stringerDepth below the nosings to just above them; cut: a beam under
            // the treads. Each is set inside the stair, like the flights' stringers.
            if spec.stringerStyle == .closed || spec.stringerStyle == .cut {
                func nosing(_ c: Double, _ ts: [Double]) -> Double {
                    if c <= ts[0] { return z + r }
                    for j in 1..<ts.count where c <= ts[j] {
                        let span = ts[j] - ts[j - 1]
                        let f = span < 1e-6 ? 1 : (c - ts[j - 1]) / span
                        return z + (Double(j) + f) * r
                    }
                    return z + Double(ts.count) * r
                }
                for (poly, cum, ts) in [(inner, innerCum, edges.map(\.tIn)), (outer, outerCum, edges.map(\.tOut))] {
                    guard let lo = ts.first, let hi = ts.last, hi - lo > 1 else { continue }
                    // Sample the boundary at every edge and every corner between the first and last.
                    var cs = ts
                    for (i, c) in cum.enumerated() where c > lo && c < hi { _ = i; cs.append(c) }
                    cs.sort()
                    func at(_ c: Double) -> Vec2 {
                        for i in 1..<poly.count where c <= cum[i] + 1e-9 {
                            let span = cum[i] - cum[i - 1]
                            return poly[i - 1] + (poly[i] - poly[i - 1]) * (span < 1e-9 ? 0 : (c - cum[i - 1]) / span)
                        }
                        return poly.last!
                    }
                    let mid = real((edges[k / 2].inner + edges[k / 2].outer) * 0.5)
                    for i in 1..<cs.count where cs[i] - cs[i - 1] > 1 {
                        let pa = real(at(cs[i - 1])), pb = real(at(cs[i]))
                        let ha = nosing(cs[i - 1], ts), hb = nosing(cs[i], ts)
                        var n = (pb - pa).normalized.perpendicular
                        if n.dot(mid - (pa + pb) * 0.5) < 0 { n = -n }       // into the stair
                        let (za0, za1, zb0, zb1): (Double, Double, Double, Double) = spec.stringerStyle == .closed
                            ? (ha - spec.stringerDepth, ha + t, hb - spec.stringerDepth, hb + t)
                            : (ha - r - t - 200, ha - r - t, hb - r - t - 200, hb - r - t)
                        let side = [Vec3(pa.x, pa.y, za0), Vec3(pb.x, pb.y, zb0), Vec3(pb.x, pb.y, zb1), Vec3(pa.x, pa.y, za1)]
                        let plane = Plane(origin: side[0], normal: Vec3(n.x, n.y, 0))
                        let poly2 = Polygon2(outer: side.map { plane.to2D($0) }).normalized()
                        guard poly2.area > 1 else { continue }
                        mesh.appendPart(TriMesh.extrude(poly2, on: plane, height: spec.stringerThickness), name: "Vange i sving",
                                        length: (pb - pa).length, width: abs(zb1 - zb0) + abs(za1 - za0) / 2 + 200,
                                        thickness: spec.stringerThickness, material: "Vange limtre/LVL \(Int(spec.stringerThickness)) mm")
                    }
                }
            }
            // Handrail points at each turning tread's front edge, 40 mm in from either end.
            for jj in 0..<k {
                let e = edges[jj]
                let d = e.outer - e.inner
                guard d.length > 80 else { continue }
                let innerP = real(e.inner + d.normalized * 40), outerP = real(e.outer - d.normalized * 40)
                railPoint(left: turnLeft, innerP, top: z + Double(jj + 1) * r)
                railPoint(left: !turnLeft, outerP, top: z + Double(jj + 1) * r)
                // The outer rail follows the walls into the corner (40 in from both) instead
                // of cutting across it.
                for i in 1..<(outer.count - 1) where outerCum[i] > edges[jj].tOut && outerCum[i] < edges[jj + 1].tOut {
                    let q = outer[i]
                    let c = q + (outer[i - 1] - q).normalized * 40 + (outer[i + 1] - q).normalized * 40
                    railPoint(left: !turnLeft, real(c), top: z + Double(jj + 1) * r)
                }
            }
            z += Double(k) * r
            run += Double(k) * g
            // The next flight starts at edge k, straight across the second flight.
            let last = edges[k]
            if halfTurn {
                // Climbing back along −U; its right edge is the outer side for a left turn.
                let origin = turnLeft ? Vec2(last.outer.x, 2 * w + gap + extra) : Vec2(last.inner.x, w + gap)
                frame = Frame(origin: real(origin), dir: -frame.dir)
            } else if turnLeft {
                frame = Frame(origin: real(Vec2(w, last.outer.y)), dir: left)
            } else {
                frame = Frame(origin: real(Vec2(0, last.inner.y)), dir: -left)
            }
        }

        /// Spiral stair: wedge treads around a central column, the going measured on the walking line.
        func spiral() {
            let rc = spec.spiralCoreDiameter / 2
            let outerR = rc + w
            let rw = rc + min(max(spec.walkingLineOffset, 100), w - 50)
            let sign: Double = spec.turnsLeft ? 1 : -1
            let dTheta = g / rw * sign
            let nose = spec.nosing / rw * sign
            let steps = sol.flightSteps[0]
            let c = spec.origin
            func at(_ radius: Double, _ theta: Double) -> Vec2 { c + Vec2(cos(theta), sin(theta)) * radius }
            var railPts: [Vec3] = []
            for i in 0..<steps {
                let a0 = spec.direction + Double(i) * dTheta - nose, a1 = spec.direction + Double(i + 1) * dTheta
                let top = z + Double(i + 1) * r
                var ring: [Vec2] = []
                let segs = 6
                for k in 0...segs { ring.append(at(outerR, a0 + (a1 - a0) * Double(k) / Double(segs))) }
                ring.append(at(rc, a1)); ring.append(at(rc, a0))
                let poly = Polygon2(outer: ring).normalized()
                treadNo += 1
                appendPolygonPart(TriMesh.extrude(poly, on: Plane(origin: Vec3(0, 0, top - t), normal: .unitZ), height: t), poly.outer,
                                  name: "Trinn \(treadNo)", thickness: t, stock: "Eik limt \(Int(t)) mm")
                footprint.append(poly)
                treads.append(Tread(polygon: poly, top: top))
                snaps.append(Vec3(at(outerR, a1).x, at(outerR, a1).y, top))
                railPts.append(Vec3(at(outerR - 30, a0 + nose).x, at(outerR - 30, a0 + nose).y, top + spec.handrailHeight))
                if i == steps - 1 { railPts.append(Vec3(at(outerR - 30, a1).x, at(outerR - 30, a1).y, top + spec.handrailHeight)) }
            }
            // Central column.
            var column: [Vec2] = []
            for k in 0..<24 { column.append(at(rc, Double(k) / 24 * 2 * .pi)) }
            mesh.append(TriMesh.extrude(Polygon2(outer: column).normalized(), on: Plane(origin: Vec3(0, 0, z), normal: .unitZ),
                                        height: Double(steps) * r + spec.handrailHeight))
            // Handrail and balusters on the outer edge (the column is the inner rail).
            if spec.handrailLeft || spec.handrailRight {
                for i in 0..<(railPts.count - 1) {
                    let a = railPts[i], b = railPts[i + 1]
                    let d = Vec2(b.x - a.x, b.y - a.y)
                    guard d.length > 1e-9 else { continue }
                    let n2 = d.perpendicular.normalized
                    let rail = [a, b, Vec3(b.x, b.y, b.z + 40), Vec3(a.x, a.y, a.z + 40)]
                    let plane = Plane(origin: rail[0], normal: Vec3(n2.x, n2.y, 0))
                    railMesh.append(TriMesh.extrude(Polygon2(outer: rail.map { plane.to2D($0) }).normalized(), on: plane, height: 30))
                    handrail += (b - a).length
                    let baseZ = a.z - spec.handrailHeight
                    balusterRow(Vec2(a.x, a.y), Vec2(b.x, b.y), base: { _ in baseZ }, rail: { s in a.z + (b.z - a.z) * s })
                }
            }
            z += Double(steps) * r
            run += Double(steps) * g
        }

        switch spec.kind {
        case .spiral:
            spiral()
        case .straight:
            flight(sol.flightSteps[0], isLastFlight: true)
        case .lShaped:
            flight(sol.flightSteps[0])
            landing(turnLeft: spec.turnsLeft, half: false)
            flight(sol.flightSteps[1], width: spec.width + extra, isLastFlight: true)
        case .lShapedWinder:
            flight(sol.flightSteps[0])
            winders(turnLeft: spec.turnsLeft, halfTurn: false)
            flight(sol.flightSteps[1], width: spec.width + extra, isLastFlight: true)
        case .uShapedWinder:
            flight(sol.flightSteps[0])
            winders(turnLeft: spec.turnsLeft, halfTurn: true)
            flight(sol.flightSteps[1], width: spec.width + extra, isLastFlight: true)
        case .uShaped:
            flight(sol.flightSteps[0])
            landing(turnLeft: spec.turnsLeft, half: true)
            flight(sol.flightSteps[1], width: spec.width + extra, isLastFlight: true)
        }
        // Continuous handrails: a 40 × 50 rail whose top runs handrailHeight above the nosing
        // line, posts at the ends and balusters per tread where the side is open.
        let hh = spec.handrailHeight
        var glassMesh = TriMesh()
        if let path = spec.leftRailPath, path.count >= 2 {
            // A given rail line: sampled about every going, each point at the top of the tread
            // it passes over (or the nearest one).
            func treadTop(_ p: Vec2) -> Double {
                let near = treads.min { a, b in
                    let da = a.polygon.contains(p) ? 0 : a.polygon.distanceToBoundary(p)
                    let db = b.polygon.contains(p) ? 0 : b.polygon.distanceToBoundary(p)
                    return da < db
                }
                return near?.top ?? spec.baseZ
            }
            railLeft = []
            for i in 0..<(path.count - 1) {
                let a = path[i], b = path[i + 1], len = a.distance(to: b)
                let n = max(1, Int((len / g).rounded(.up)))
                for k in 0..<n { let p = a + (b - a) * (Double(k) / Double(n)); railLeft.append((p, treadTop(p))) }
            }
            railLeft.append((path.last!, treadTop(path.last!)))
        }
        for (on, rawPts, wall) in [(spec.handrailLeft, railLeft, spec.wallLeft), (spec.handrailRight, railRight, spec.wallRight)] where on && rawPts.count >= 2 {
            // Where the rail points bunch up at an inner corner (winders' narrow ends) the rail
            // would zig-zag almost vertically: run it into a newel post there instead.
            var pts: [(Vec2, Double)] = []
            var newels: [(Vec2, Double, Double)] = []
            for p in rawPts {
                if let last = pts.last, last.0.distance(to: p.0) < 120 {
                    if let i = newels.lastIndex(where: { $0.0.distance(to: last.0) < 1 }) { newels[i].2 = p.1 } else { newels.append((last.0, last.1, p.1)) }
                    pts[pts.count - 1] = (last.0, p.1)
                    continue
                }
                pts.append(p)
            }
            for (p, low, high) in newels where !wall && !guarded(p) {
                let hp = 35.0
                let ring = [p + Vec2(-hp, -hp), p + Vec2(hp, -hp), p + Vec2(hp, hp), p + Vec2(-hp, hp)]
                postCount += 1
                railMesh.appendPart(TriMesh.extrude(Polygon2(outer: ring).normalized(), on: Plane(origin: Vec3(0, 0, low - t), normal: .unitZ), height: high - low + t + hh + 40),
                                    name: "Stolpe \(postCount)", length: high - low + t + hh + 40, width: 2 * hp, thickness: 2 * hp, material: "Stolpe \(Int(2 * hp))×\(Int(2 * hp))")
            }
            // Where no newel stands at an inner corner (a wall or a guard there) the rail cuts
            // across the corner instead of dropping into it.
            // TEK17 § 12-16: a handrail on both sides all the way, so against a guard (a slat
            // wall or screen) the rail still runs round the inner corner, fixed to the guard,
            // without posts.
            for (p, _, _) in newels where wall || guarded(p) {
                guard let i = pts.firstIndex(where: { $0.0.distance(to: p) < 1 }), i > 0, i < pts.count - 1 else { continue }
                pts.remove(at: i)
            }
            // Rail heights as a taut string: between handrailHeight − 100 and handrailHeight
            // above the treads (TEK17: 0.8–0.9 m), as straight as that allows, so the rail
            // bends only where it must instead of at every winder.
            var dist: [Double] = [0]
            for i in 1..<pts.count { dist.append(dist[i - 1] + pts[i].0.distance(to: pts[i - 1].0)) }
            let hi = pts.map { $0.1 + hh }, lo = pts.map { $0.1 + hh - 100 }
            var rz = hi
            if pts.count > 2 {
                let n = pts.count
                for _ in 0..<400 {
                    for i in 1..<(n - 1) {
                        let span = dist[i + 1] - dist[i - 1]
                        let lerp = span < 1e-6 ? rz[i] : rz[i - 1] + (rz[i + 1] - rz[i - 1]) * (dist[i] - dist[i - 1]) / span
                        rz[i] = min(hi[i], max(lo[i], lerp))
                    }
                    // The ends float in the band too, continuing the line next to them.
                    let s0 = dist[2] - dist[1], s1 = dist[n - 2] - dist[n - 3]
                    if s0 > 1e-6 { rz[0] = min(hi[0], max(lo[0], rz[1] - (rz[2] - rz[1]) * (dist[1] - dist[0]) / s0)) }
                    if s1 > 1e-6 { rz[n - 1] = min(hi[n - 1], max(lo[n - 1], rz[n - 2] + (rz[n - 2] - rz[n - 3]) * (dist[n - 1] - dist[n - 2]) / s1)) }
                }
            }
            // The rail itself in as few straight pieces as the heights and plan allow.
            var keep = [0]
            for i in 1..<(pts.count - 1) {
                let a = keep.last!
                let d1 = pts[i].0 - pts[a].0, d2 = pts[i + 1].0 - pts[i].0
                let s1 = (rz[i] - rz[a]) / max(1e-6, dist[i] - dist[a]), s2 = (rz[i + 1] - rz[i]) / max(1e-6, dist[i + 1] - dist[i])
                let straight = abs(d1.normalized.perpendicular.dot(d2.normalized)) < 0.002 && abs(s1 - s2) < 0.002
                if !straight { keep.append(i) }
            }
            keep.append(pts.count - 1)
            for k in 0..<(keep.count - 1) {
                let i = keep[k], j = keep[k + 1]
                let (pa, pb) = (pts[i].0, pts[j].0)
                let a = Vec3(pa.x, pa.y, rz[i]), b = Vec3(pb.x, pb.y, rz[j])
                let d = pb - pa
                guard d.length > 1 else { continue }
                let n2 = d.perpendicular.normalized
                let quad = [Vec3(a.x, a.y, a.z - 50), Vec3(b.x, b.y, b.z - 50), b, a]
                let plane = Plane(origin: quad[0] - Vec3(n2.x, n2.y, 0) * 20, normal: Vec3(n2.x, n2.y, 0))
                railMesh.appendPart(TriMesh.extrude(Polygon2(outer: quad.map { plane.to2D($0 - Vec3(n2.x, n2.y, 0) * 20) }).normalized(), on: plane, height: 40),
                                    name: "Håndløper", length: (b - a).length, width: 50, thickness: 40, material: "Håndløper 40×50 eik")
                handrail += (b - a).length
            }
            for i in 0..<(pts.count - 1) {
                let (pa, ba) = pts[i], (pb, bb) = pts[i + 1]
                let a = Vec3(pa.x, pa.y, rz[i]), b = Vec3(pb.x, pb.y, rz[i + 1])
                let d = pb - pa
                guard d.length > 1 else { continue }
                let n2 = d.perpendicular.normalized
                if !wall && spec.slatScreen {
                    // Vertical slats standing on the floor, tops following the rail top.
                    let dd = pb - pa, len = dd.length
                    let dir = dd / len, nn = dir.perpendicular
                    let pitch = 32.0 + 70.0
                    let count = max(1, Int((len / pitch).rounded(.up)))
                    for k in 0..<count {
                        let s0 = (Double(k) + 0.5) / Double(count)
                        let c = pa + dd * s0
                        guard !guarded(c) else { continue }
                        let top = a.z + (b.z - a.z) * s0
                        let hu: Vec2 = dir * 16, hv: Vec2 = nn * 32
                        let q0: Vec2 = c - hu - hv, q1: Vec2 = c + hu - hv, q2: Vec2 = c + hu + hv, q3: Vec2 = c - hu + hv
                        railMesh.append(TriMesh.extrude(Polygon2(outer: [q0, q1, q2, q3]).normalized(), on: Plane(origin: Vec3(0, 0, spec.baseZ), normal: .unitZ), height: top - spec.baseZ))
                        balusterCount += 1
                    }
                } else if !wall && spec.glassBalustrade {
                    // A laminated pane under the rail, 60 above the nosings, 17.5 thick.
                    let mid = (pa + pb) * 0.5
                    if !guarded(mid) {
                        let n3 = Vec3(n2.x, n2.y, 0)
                        let pane = [Vec3(pa.x, pa.y, ba + 60), Vec3(pb.x, pb.y, bb + 60), Vec3(b.x, b.y, b.z - 70), Vec3(a.x, a.y, a.z - 70)]
                        let gp = Plane(origin: pane[0] - n3 * 8.75, normal: n3)
                        glassMesh.append(TriMesh.extrude(Polygon2(outer: pane.map { gp.to2D($0 - n3 * 8.75) }).normalized(), on: gp, height: 17.5))
                    }
                } else if !wall {
                    balusterRow(pa, pb, base: { _ in ba }, rail: { s in a.z - 50 + (b.z - a.z) * s })
                }
            }
            guard !wall else { continue }
            for (p, base) in [pts.first!, pts.last!] where !guarded(p) {
                let hp = post / 2
                let ring = [p + Vec2(-hp, -hp), p + Vec2(hp, -hp), p + Vec2(hp, hp), p + Vec2(-hp, hp)]
                railMesh.append(TriMesh.extrude(Polygon2(outer: ring).normalized(), on: Plane(origin: Vec3(0, 0, base - t), normal: .unitZ),
                                                height: t + hh + (spec.newelPosts ? 80 : 0)))
                postCount += 1
            }
        }
        mesh.assignSlotsByNormal(up: 0, down: 1, side: 1)   // treads; stringers, risers and undersides
        mesh.append(railMesh, slot: 2)
        mesh.append(glassMesh, slot: 4)
        if spec.showHeadroom {
            var clearance = TriMesh()
            for tr in treads {
                clearance.append(TriMesh.extrude(tr.polygon, on: Plane(origin: Vec3(0, 0, tr.top), normal: .unitZ), height: spec.headroomClearance))
            }
            mesh.append(clearance, slot: 3)
        }
        return Output(mesh: mesh, solution: sol, snapPoints: snaps, footprint: footprint, run: run, handrailLength: handrail,
                      treads: treads, balusterCount: balusterCount, postCount: postCount)
    }
}
