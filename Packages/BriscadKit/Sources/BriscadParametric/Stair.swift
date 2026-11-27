import BriscadCore
import BriscadGeometry
import Foundation

/// A staircase: straight, L-shaped (quarter landing) or U-shaped (half landing).
/// The first flight starts at `origin` and climbs along `direction`; later flights turn
/// `turnsLeft` or right. Dimensions in mm, local to the owning entity.
public struct StairSpec: Codable, Sendable, Equatable, Hashable {
    public enum Kind: String, Codable, Sendable, CaseIterable, Identifiable {
        case straight, lShaped, uShaped
        public var id: String { rawValue }
        public var title: String {
            switch self { case .straight: "Rett"; case .lShaped: "L-trapp (repos)"; case .uShaped: "U-trapp (repos)" }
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

    public init(kind: Kind = .straight, origin: Vec2 = .zero, direction: Double = 0, turnsLeft: Bool = false,
                baseZ: Double = 0, totalRise: Double = 2700, width: Double = 900, riserCount: Int? = nil, going: Double? = nil,
                firstFlightSteps: Int? = nil, nosing: Double = 25, treadThickness: Double = 40, closedRisers: Bool = true,
                stringerThickness: Double = 45, stringerDepth: Double = 280, handrailLeft: Bool = false, handrailRight: Bool = true,
                handrailHeight: Double = 900) {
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
        case .straight:
            flights = [steps]
        case .lShaped, .uShaped:
            // The landing takes one riser of its own.
            let treads = max(2, steps - 1)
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
        func box(_ frame: Frame, u0: Double, u1: Double, v0: Double, v1: Double, z0: Double, z1: Double) {
            let corners = [frame.point(u0, v0), frame.point(u1, v0), frame.point(u1, v1), frame.point(u0, v1)]
            let poly = Polygon2(outer: corners).normalized()
            mesh.append(TriMesh.extrude(poly, on: Plane(origin: Vec3(0, 0, z0), normal: .unitZ), height: z1 - z0))
        }

        var frame = Frame(origin: spec.origin, dir: Vec2(cos(spec.direction), sin(spec.direction)))
        var z = spec.baseZ
        var run = 0.0
        var handrail = 0.0
        let g = sol.going, r = sol.riserHeight

        func flight(_ steps: Int) {
            let length = Double(steps) * g
            for i in 0..<steps {
                let u0 = Double(i) * g, u1 = u0 + g + spec.nosing
                let top = z + Double(i + 1) * r
                box(frame, u0: u0 - spec.nosing, u1: u1 - spec.nosing, v0: 0, v1: w, z0: top - t, z1: top)
                if spec.closedRisers {
                    box(frame, u0: u0, u1: u0 + 20, v0: 0, v1: w, z0: top - r, z1: top - t)
                }
                snaps.append(Vec3(frame.point(u0, 0).x, frame.point(u0, 0).y, top))
                snaps.append(Vec3(frame.point(u0, w).x, frame.point(u0, w).y, top))
            }
            // Closed stringers on both sides: a parallelogram under the nosing line.
            for side in [0.0, w - spec.stringerThickness] {
                let p0 = frame.point(0, side), p1 = frame.point(length, side)
                let zb0 = z - spec.stringerDepth + r, zt0 = z + r + t
                let zb1 = zb0 + Double(steps) * r, zt1 = zt0 + Double(steps) * r
                let sidePoly = [Vec3(p0.x, p0.y, zb0), Vec3(p1.x, p1.y, zb1), Vec3(p1.x, p1.y, zt1), Vec3(p0.x, p0.y, zt0)]
                let plane = Plane(origin: sidePoly[0], normal: Vec3(frame.left.x, frame.left.y, 0))
                let poly2 = Polygon2(outer: sidePoly.map { plane.to2D($0) }).normalized()
                mesh.append(TriMesh.extrude(poly2, on: plane, height: spec.stringerThickness))
            }
            // Handrails: posts at the ends, rail at handrailHeight above the nosings.
            let rails: [(Bool, Double)] = [(spec.handrailLeft, w - 30), (spec.handrailRight, 0)]
            for (on, v) in rails where on {
                let zStart = z + r + spec.handrailHeight, zEnd = z + Double(steps) * r + spec.handrailHeight
                let a = frame.point(0, v), b = frame.point(length, v)
                let rail = [Vec3(a.x, a.y, zStart), Vec3(b.x, b.y, zEnd), Vec3(b.x, b.y, zEnd + 40), Vec3(a.x, a.y, zStart + 40)]
                let plane = Plane(origin: rail[0], normal: Vec3(frame.left.x, frame.left.y, 0))
                mesh.append(TriMesh.extrude(Polygon2(outer: rail.map { plane.to2D($0) }).normalized(), on: plane, height: 30))
                for (u, zz) in [(0.0, z + r), (length, z + Double(steps) * r)] {
                    box(frame, u0: u, u1: u + 40, v0: v, v1: v + 40, z0: zz, z1: zz + spec.handrailHeight)
                }
                handrail += (Vec3(b.x, b.y, zEnd) - Vec3(a.x, a.y, zStart)).length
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
            mesh.append(TriMesh.extrude(poly, on: Plane(origin: Vec3(0, 0, top - 200), normal: .unitZ), height: 200))
            footprint.append(poly)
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

        switch spec.kind {
        case .straight:
            flight(sol.flightSteps[0])
        case .lShaped:
            flight(sol.flightSteps[0])
            landing(turnLeft: spec.turnsLeft, half: false)
            flight(sol.flightSteps[1])
        case .uShaped:
            flight(sol.flightSteps[0])
            landing(turnLeft: spec.turnsLeft, half: true)
            flight(sol.flightSteps[1])
        }
        return Output(mesh: mesh, solution: sol, snapPoints: snaps, footprint: footprint, run: run, handrailLength: handrail)
    }
}
