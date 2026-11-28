import BriscadCore
import BriscadGeometry
import Foundation

/// Loose furniture and soft furnishings (sofa, beds, tables, chairs, rugs, curtains, plants).
/// Local frame like a cabinet: x along the wall (0 … width), the front at y = 0, the back
/// (against the wall) at y = depth, the floor at z = 0. They belong on the furnishing tag so
/// they can be hidden as a group.
///
/// Material slots: 0 wood (frame, tops), 1 upholstery, 2 metal (legs, rails, screens),
/// 3 soft textiles (bedding, cushions, rug, curtains, foliage), 4 accent (pot, throw).
public struct FurnitureSpec: Codable, Sendable, Equatable, Hashable {
    public enum Kind: String, Codable, Sendable, CaseIterable, Identifiable {
        case sofa, armchair, coffeeTable, sideTable, diningTable, diningChair, barStool
        case bed, nightstand, desk, tvBench, tv, bookcase, rug, curtain, plant
        public var id: String { rawValue }
        public var title: String {
            switch self {
            case .sofa: "Sofa"
            case .armchair: "Lenestol"
            case .coffeeTable: "Sofabord"
            case .sideTable: "Sidebord"
            case .diningTable: "Spisebord"
            case .diningChair: "Spisestol"
            case .barStool: "Barkrakk"
            case .bed: "Seng"
            case .nightstand: "Nattbord"
            case .desk: "Skrivebord"
            case .tvBench: "TV-benk"
            case .tv: "TV"
            case .bookcase: "Bokhylle"
            case .rug: "Teppe"
            case .curtain: "Gardin"
            case .plant: "Plante"
            }
        }
        /// Usual size: width along the wall, depth out from it, height.
        public var defaultSize: (width: Double, depth: Double, height: Double) {
            switch self {
            case .sofa: (2200, 950, 780)
            case .armchair: (820, 850, 780)
            case .coffeeTable: (1100, 600, 380)
            case .sideTable: (450, 450, 500)
            case .diningTable: (2000, 900, 740)
            case .diningChair: (460, 520, 800)
            case .barStool: (400, 400, 650)
            case .bed: (1800, 2100, 1050)
            case .nightstand: (450, 400, 450)
            case .desk: (1400, 700, 740)
            case .tvBench: (1800, 420, 450)
            case .tv: (1450, 50, 830)
            case .bookcase: (900, 350, 2000)
            case .rug: (2400, 1700, 12)
            case .curtain: (1500, 120, 2400)
            case .plant: (500, 500, 1300)
            }
        }
        /// Soft furnishings (textiles) as opposed to furniture.
        public var isTextile: Bool { self == .rug || self == .curtain }
    }

    public var kind: Kind
    public var width: Double
    public var depth: Double
    public var height: Double

    public init(kind: Kind, width: Double? = nil, depth: Double? = nil, height: Double? = nil) {
        let d = kind.defaultSize
        self.kind = kind
        self.width = width ?? d.width
        self.depth = depth ?? d.depth
        self.height = height ?? d.height
    }

    /// Plan symbol: outlines drawn thin (the outer shape and the main parts).
    public var planRings: [[Vec2]] {
        let w = width, d = depth
        func rect(_ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double) -> [Vec2] { [Vec2(x0, y0), Vec2(x1, y0), Vec2(x1, y1), Vec2(x0, y1)] }
        switch kind {
        case .sofa, .armchair:
            let arm = min(180, w * 0.12), back = min(220, d * 0.25)
            return [rect(0, 0, w, d), rect(arm, 0, w - arm, d - back)]
        case .bed:
            return [rect(0, 0, w, d), rect(30, d - 500, w / 2 - 20, d - 120), rect(w / 2 + 20, d - 500, w - 30, d - 120), rect(0, 0, w, d - 550)]
        case .sideTable, .barStool, .plant:
            return [Shapes.circle(Vec2(w / 2, d / 2), min(w, d) / 2, 24)]
        case .curtain:
            return [rect(0, 0, w, d)]
        default:
            return [rect(0, 0, w, d)]
        }
    }
}

/// Small mesh builders shared by furniture and light fittings.
enum Shapes {
    static func circle(_ c: Vec2, _ r: Double, _ n: Int = 24) -> [Vec2] {
        (0..<n).map { k in let a = 2 * Double.pi * Double(k) / Double(n); return c + Vec2(cos(a), sin(a)) * r }
    }

    /// A rectangle with rounded corners (counter-clockwise).
    static func roundedRect(_ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double, _ r0: Double, seg: Int = 4) -> [Vec2] {
        let r = max(0, min(r0, (x1 - x0) / 2 - 0.1, (y1 - y0) / 2 - 0.1))
        guard r > 0.5 else { return [Vec2(x0, y0), Vec2(x1, y0), Vec2(x1, y1), Vec2(x0, y1)] }
        let corners: [(Vec2, Double)] = [(Vec2(x1 - r, y0 + r), -Double.pi / 2), (Vec2(x1 - r, y1 - r), 0), (Vec2(x0 + r, y1 - r), Double.pi / 2), (Vec2(x0 + r, y0 + r), Double.pi)]
        var pts: [Vec2] = []
        for (c, a0) in corners {
            for k in 0...seg {
                let a = a0 + Double.pi / 2 * Double(k) / Double(seg)
                pts.append(c + Vec2(cos(a), sin(a)) * r)
            }
        }
        return pts
    }

    /// A centred w × h rectangle with its corners chamfered by `c` (an octagon; a plain
    /// rectangle when c is 0).
    static func chamferRect(_ w: Double, _ h: Double, _ c0: Double) -> [Vec2] {
        let a = w / 2, b = h / 2, c = max(0, min(c0, a - 0.1, b - 0.1))
        guard c > 0.05 else { return [Vec2(-a, -b), Vec2(a, -b), Vec2(a, b), Vec2(-a, b)] }
        return [Vec2(-a + c, -b), Vec2(a - c, -b), Vec2(a, -b + c), Vec2(a, b - c), Vec2(a - c, b), Vec2(-a + c, b), Vec2(-a, b - c), Vec2(-a, -b + c)]
    }

    /// A straight member from `a` to `b` whose cross-section `section` is given in
    /// (`across`, `up`) coordinates about the axis: a slat, a post, a rail.
    static func member(from a: Vec3, to b: Vec3, section: [Vec2], across: Vec3, up: Vec3) -> TriMesh {
        let len = a.distance(to: b)
        guard len > 1e-6 else { return TriMesh() }
        let d = (b - a) / len
        let plane = Plane(origin: a, normal: d)
        let ring = section.map { plane.to2D(a + across * $0.x + up * $0.y) }
        return TriMesh.extrude(Polygon2(outer: ring).normalized(), on: plane, height: len)
    }

    static func prism(_ ring: [Vec2], _ z0: Double, _ z1: Double) -> TriMesh {
        TriMesh.extrude(Polygon2(outer: ring).normalized(), on: Plane(origin: Vec3(0, 0, z0), normal: .unitZ), height: z1 - z0)
    }

    static func box(_ x0: Double, _ y0: Double, _ z0: Double, _ x1: Double, _ y1: Double, _ z1: Double) -> TriMesh {
        TriMesh.box(origin: Vec3(x0, y0, z0), size: Vec3(x1 - x0, y1 - y0, z1 - z0))
    }

    static func cylinder(_ c: Vec2, _ r: Double, _ z0: Double, _ z1: Double, _ n: Int = 16) -> TriMesh {
        prism(circle(c, r, n), z0, z1)
    }

    /// A soft block (cushion, mattress, upholstered body): a rounded rectangle in plan whose
    /// top and bottom edges are eased by `ease`, so it reads as padded rather than cut.
    static func soft(_ x0: Double, _ y0: Double, _ z0: Double, _ x1: Double, _ y1: Double, _ z1: Double, r: Double, ease e0: Double) -> TriMesh {
        let e = max(0, min(e0, (z1 - z0) / 2 - 0.5, (x1 - x0) / 2 - 1, (y1 - y0) / 2 - 1))
        guard e > 1 else { return prism(roundedRect(x0, y0, x1, y1, r), z0, z1) }
        let inner = roundedRect(x0 + e, y0 + e, x1 - e, y1 - e, max(r - e, 2))
        let outer = roundedRect(x0, y0, x1, y1, r)
        // Rings of the same count: both rounded rects use the same corner segments.
        let rings: [([Vec2], Double)] = [(inner, z0), (outer, z0 + e * 0.7), (outer, z1 - e * 0.7), (inner, z1)]
        return loft(rings)
    }

    /// Side surface through rings of equal count (bottom to top), capped at both ends.
    static func loft(_ rings: [([Vec2], Double)]) -> TriMesh {
        var m = TriMesh()
        guard let first = rings.first, let last = rings.last else { return m }
        let n = first.0.count
        guard rings.allSatisfy({ $0.0.count == n }) else { return m }
        for j in 0..<(rings.count - 1) {
            let (ra, za) = rings[j], (rb, zb) = rings[j + 1]
            for i in 0..<n {
                let a = Vec3(ra[i].x, ra[i].y, za), b = Vec3(ra[(i + 1) % n].x, ra[(i + 1) % n].y, za)
                let c = Vec3(rb[(i + 1) % n].x, rb[(i + 1) % n].y, zb), d = Vec3(rb[i].x, rb[i].y, zb)
                let nrm = (b - a).cross(d - a).normalized
                let base = UInt32(m.positions.count)
                m.positions += [a, b, c, d]
                m.normals += [nrm, nrm, nrm, nrm]
                m.indices += [base, base + 1, base + 2, base, base + 2, base + 3]
            }
        }
        m.addFace(Polygon2(outer: first.0).normalized(), on: Plane(origin: Vec3(0, 0, first.1), normal: .unitZ), flip: true)
        m.addFace(Polygon2(outer: last.0).normalized(), on: Plane(origin: Vec3(0, 0, last.1), normal: .unitZ))
        return m
    }

    /// Surface of revolution about the vertical through `c`: `profile` is (radius, z) from
    /// bottom to top; smooth normals. Open where the radius is not zero at the ends.
    static func lathe(_ c: Vec2, _ profile: [(Double, Double)], _ n: Int = 32) -> TriMesh {
        var m = TriMesh()
        guard profile.count >= 2 else { return m }
        let base = UInt32(m.positions.count)
        for (i, (r, z)) in profile.enumerated() {
            let prev = profile[max(0, i - 1)], next = profile[min(profile.count - 1, i + 1)]
            let dr = next.0 - prev.0, dz = next.1 - prev.1
            let len = max(1e-9, (dr * dr + dz * dz).squareRoot())
            let nr = dz / len, nz = -dr / len
            for k in 0...n {
                let a = 2 * Double.pi * Double(k) / Double(n)
                m.positions.append(Vec3(c.x + r * cos(a), c.y + r * sin(a), z))
                m.normals.append(Vec3(nr * cos(a), nr * sin(a), nz))
            }
        }
        let row = UInt32(n + 1)
        for i in 0..<UInt32(profile.count - 1) {
            for k in 0..<UInt32(n) {
                let a = base + i * row + k, b = a + 1, d = a + row, cc = d + 1
                m.indices += [a, b, cc, a, cc, d]
            }
        }
        return m
    }

    /// An ellipsoid (sphere when the radii agree) centred at `c`.
    static func ellipsoid(_ c: Vec3, _ rx: Double, _ rz: Double, _ n: Int = 24) -> TriMesh {
        let profile: [(Double, Double)] = (0...12).map { k in
            let t = -Double.pi / 2 + Double.pi * Double(k) / 12
            return (rx * cos(t), rz * sin(t))
        }
        return lathe(c.xy, profile, n).transformed(by: .translation(Vec3(0, 0, c.z)))
    }
}

public enum FurnitureGenerator {
    public static func mesh(_ s: FurnitureSpec) -> TriMesh {
        var wood = TriMesh(), uph = TriMesh(), metal = TriMesh(), soft = TriMesh(), accent = TriMesh()
        let w = s.width, d = s.depth, h = s.height
        func legs(_ inset: Double, _ size: Double, _ z1: Double, round: Bool = false, into m: inout TriMesh) {
            for (x, y) in [(inset, inset), (w - inset, inset), (w - inset, d - inset), (inset, d - inset)] {
                if round { m.append(Shapes.cylinder(Vec2(x, y), size / 2, 0, z1, 12)) }
                else { m.append(Shapes.box(x - size / 2, y - size / 2, 0, x + size / 2, y + size / 2, z1)) }
            }
        }
        switch s.kind {
        case .sofa, .armchair:
            // Low plinth on short dark legs, padded arms and back, loose seat and back cushions.
            let arm = min(180, w * 0.12), backD = min(220, d * 0.25), legH = 70.0
            let baseTop = 300.0, seatTop = 440.0
            legs(60, 40, legH, into: &metal)
            uph.append(Shapes.soft(0, 0, legH, w, d, baseTop, r: 30, ease: 25))
            uph.append(Shapes.soft(0, 0, legH, arm, d, 620, r: 40, ease: 40))
            uph.append(Shapes.soft(w - arm, 0, legH, w, d, 620, r: 40, ease: 40))
            uph.append(Shapes.soft(arm - 10, d - backD, baseTop - 10, w - arm + 10, d, h - 120, r: 40, ease: 40))
            let inner = w - 2 * arm, n = inner > 1700 ? 3 : (inner > 1000 ? 2 : 1)
            let cw = inner / Double(n)
            for k in 0..<n {
                let x0 = arm + Double(k) * cw
                uph.append(Shapes.soft(x0 + 4, 10, baseTop, x0 + cw - 4, d - backD + 10, seatTop, r: 40, ease: 45))
                uph.append(Shapes.soft(x0 + 6, d - backD - 170, seatTop - 10, x0 + cw - 6, d - backD + 30, h - 30, r: 50, ease: 60))
            }
            if s.kind == .sofa {
                // Two scatter cushions against the arms.
                let top = min(seatTop + 400, h - 60)
                accent.append(Shapes.soft(arm + 40, d - backD - 290, seatTop - 20, arm + 480, d - backD - 150, top, r: 60, ease: 50))
                accent.append(Shapes.soft(w - arm - 480, d - backD - 290, seatTop - 20, w - arm - 40, d - backD - 150, top, r: 60, ease: 50))
            }
        case .coffeeTable:
            wood.append(Shapes.soft(0, 0, h - 35, w, d, h, r: 60, ease: 6))
            wood.append(Shapes.prism(Shapes.roundedRect(80, 80, w - 80, d - 80, 40), 120, 140))
            legs(80, 45, h - 35, round: true, into: &wood)
        case .sideTable:
            let c = Vec2(w / 2, d / 2)
            wood.append(Shapes.cylinder(c, w / 2, h - 25, h, 32))
            metal.append(Shapes.cylinder(c, 22, 15, h - 25, 16))
            metal.append(Shapes.cylinder(c, w * 0.32, 0, 15, 32))
        case .diningTable:
            wood.append(Shapes.soft(0, 0, h - 32, w, d, h, r: 12, ease: 4))
            legs(90, 60, h - 32, into: &wood)
            wood.append(Shapes.box(90, 60, h - 110, w - 90, 80, h - 32))
            wood.append(Shapes.box(90, d - 80, h - 110, w - 90, d - 60, h - 32))
        case .diningChair:
            // Oak frame, upholstered seat pad, a curved-looking back rail between the back legs.
            legs(30, 32, 440, round: true, into: &wood)
            for x in [30.0, w - 30] { wood.append(Shapes.cylinder(Vec2(x, d - 30), 16, 440, h, 12)) }
            wood.append(Shapes.soft(10, 10, 420, w - 10, d - 10, 450, r: 30, ease: 5))
            uph.append(Shapes.soft(25, 20, 450, w - 25, d - 40, 485, r: 35, ease: 12))
            wood.append(Shapes.soft(20, d - 55, h - 200, w - 20, d - 15, h - 20, r: 15, ease: 6))
        case .barStool:
            // Round padded seat on four splayed-looking steel legs with a foot ring.
            let c = Vec2(w / 2, d / 2)
            uph.append(Shapes.lathe(c, [(0, h - 50), (w * 0.46, h - 48), (w / 2, h - 30), (w * 0.47, h - 2), (0, h)]))
            for k in 0..<4 {
                let a = Double.pi / 4 + Double.pi / 2 * Double(k)
                let p = c + Vec2(cos(a), sin(a)) * (w * 0.36)
                metal.append(Shapes.cylinder(p, 11, 0, h - 50, 10))
            }
            metal.append(TriMesh.extrude(Polygon2(outer: Shapes.circle(c, w * 0.38, 32), holes: [Shapes.circle(c, w * 0.34, 32)]).normalized(),
                                         on: Plane(origin: Vec3(0, 0, 260), normal: .unitZ), height: 16))
        case .bed:
            // Upholstered frame and headboard (head at the wall, y = depth), mattress, a duvet
            // over the foot two thirds and pillows at the head.
            legs(70, 50, 110, into: &wood)
            uph.append(Shapes.soft(0, 0, 110, w, d - 80, 330, r: 30, ease: 20))
            uph.append(Shapes.soft(-30, d - 90, 110, w + 30, d, h, r: 40, ease: 30))
            soft.append(Shapes.soft(20, 20, 320, w - 20, d - 100, 540, r: 40, ease: 40))
            soft.append(Shapes.soft(-15, -15, 400, w + 15, d - 620, 600, r: 60, ease: 70))
            let pillows = w >= 1400 ? 2 : 1
            let pw = (w - 80 - Double(pillows - 1) * 40) / Double(pillows)
            for k in 0..<pillows {
                let x0 = 40 + Double(k) * (pw + 40)
                soft.append(Shapes.soft(x0, d - 560, 530, x0 + pw, d - 140, 680, r: 80, ease: 60))
            }
        case .nightstand:
            wood.append(Shapes.soft(0, 0, 120, w, d, h, r: 10, ease: 4))
            legs(40, 30, 120, round: true, into: &wood)
            metal.append(Shapes.box(w / 2 - 60, -6, h - 110, w / 2 + 60, 0, h - 95))
        case .desk:
            wood.append(Shapes.soft(0, 0, h - 28, w, d, h, r: 10, ease: 4))
            for x in [30.0, w - 30] { metal.append(Shapes.box(x - 15, 40, 0, x + 15, d - 40, 40)); metal.append(Shapes.box(x - 15, d / 2 - 20, 40, x + 15, d / 2 + 20, h - 28)) }
        case .tvBench:
            wood.append(Shapes.soft(0, 0, 120, w, d, h, r: 8, ease: 3))
            for k in 1..<3 { metal.append(Shapes.box(w * Double(k) / 3 - 2, -2, 140, w * Double(k) / 3 + 2, 0, h - 20)) }
            legs(60, 30, 120, round: true, into: &metal)
        case .tv:
            // A wall-hung screen: back at the wall (y = depth), 30 mm thin.
            metal.append(Shapes.soft(0, d - 30, 0, w, d, h, r: 4, ease: 1))
        case .bookcase:
            wood.append(Shapes.box(0, 0, 0, 20, d, h)); wood.append(Shapes.box(w - 20, 0, 0, w, d, h))
            wood.append(Shapes.box(20, d - 10, 0, w - 20, d, h))
            let shelves = max(2, Int(h / 360))
            for k in 0...shelves {
                let z = Double(k) * (h - 20) / Double(shelves)
                wood.append(Shapes.box(20, 0, z, w - 20, d - 10, z + 20))
            }
            // A few books on each shelf.
            for k in 0..<shelves {
                let z = Double(k) * (h - 20) / Double(shelves) + 20
                var x = 40.0, i = 0
                while x < w * 0.7 - 40 {
                    let bw = 25.0 + Double((i * 7) % 4) * 8, bh = 220 + Double((i * 5) % 3) * 30
                    accent.append(Shapes.box(x, 40, z, x + bw, d - 30, z + bh))
                    x += bw + 2; i += 1
                }
            }
        case .rug:
            soft.append(Shapes.soft(0, 0, 0, w, d, h, r: 20, ease: 4))
        case .curtain:
            // A wave-pleated drape hung from a ceiling track: x along the window, the folds
            // between y = 20 and y = depth - 20, 3 mm cloth, the hem 10 above the floor.
            let pitch = 120.0, amp = (d - 40) / 2, mid = d / 2
            let n = max(8, Int(w / 15))
            var front: [Vec2] = [], back: [Vec2] = []
            for k in 0...n {
                let x = w * Double(k) / Double(n)
                let y = mid + amp * sin(2 * Double.pi * x / pitch)
                front.append(Vec2(x, y - 1.5)); back.append(Vec2(x, y + 1.5))
            }
            soft.append(Shapes.prism(front + back.reversed(), 10, h - 40))
            metal.append(Shapes.box(-40, mid - 15, h - 40, w + 40, mid + 15, h))
        case .plant:
            // Ceramic pot (accent) with soil and a loose crown of leaves (soft slot, green).
            let c = Vec2(w / 2, d / 2), pr = min(w, d) * 0.36, ph = min(420, h * 0.35)
            accent.append(Shapes.lathe(c, [(0, 0), (pr * 0.8, 0), (pr, ph), (pr - 10, ph), (pr * 0.75, 15), (0, 15)]))
            wood.append(Shapes.cylinder(c, pr - 12, ph - 40, ph - 30, 24))
            metal.append(Shapes.cylinder(c, 10, ph - 40, h * 0.7, 8))
            let crown: [(Double, Double, Double, Double)] = [(0, 0, 0.72, 0.30), (0.45, 0.2, 0.62, 0.22), (-0.4, 0.3, 0.6, 0.22), (0.1, -0.45, 0.66, 0.2), (-0.2, -0.1, 0.85, 0.24)]
            for (dx, dy, zf, rf) in crown {
                soft.append(Shapes.ellipsoid(Vec3(c.x + dx * pr, c.y + dy * pr, min(h * zf, h * 0.87)), min(w, d) * rf + 40, h * 0.13))
            }
        }
        var m = TriMesh()
        m.append(wood, slot: 0)
        m.append(uph, slot: 1)
        m.append(metal, slot: 2)
        m.append(soft, slot: 3)
        m.append(accent, slot: 4)
        return m
    }

    public static func snapPoints(_ s: FurnitureSpec) -> [Vec3] {
        [Vec3(0, 0, 0), Vec3(s.width, 0, 0), Vec3(s.width, s.depth, 0), Vec3(0, s.depth, 0), Vec3(s.width / 2, s.depth / 2, s.height)]
    }
}
