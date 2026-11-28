import BriscadCore
import BriscadGeometry
import Foundation

/// Sanitary fittings: a wall-hung toilet, a washbasin, a bathtub and a shower tray. Local
/// frame like a cabinet: x along the wall (0 … width), the front at y = 0, the wall at
/// y = depth, the floor at z = 0.
public struct SanitarySpec: Codable, Sendable, Equatable, Hashable {
    public enum Kind: String, Codable, Sendable, CaseIterable, Identifiable {
        case toilet, washbasin, bathtub, shower
        public var id: String { rawValue }
        public var title: String {
            switch self {
            case .toilet: "Toalett"
            case .washbasin: "Servant"
            case .bathtub: "Badekar"
            case .shower: "Dusj"
            }
        }
        /// Usual size: width along the wall, depth out from it, height of the top.
        public var defaultSize: (width: Double, depth: Double, height: Double) {
            switch self {
            case .toilet: (360, 540, 420)
            case .washbasin: (600, 460, 850)
            case .bathtub: (1700, 750, 550)
            case .shower: (900, 900, 30)
            }
        }
    }

    /// Showers: which open side gets a glass screen with a hinged door (local frame: front at
    /// y = 0, left at x = 0, right at x = width).
    public enum ScreenSide: String, Codable, Sendable, CaseIterable { case front, left, right }

    public var kind: Kind
    public var width: Double
    public var depth: Double
    public var height: Double
    public var screen: ScreenSide?
    /// Showers: a walk-in screen (two fixed panes with a 600 opening in the middle) instead of
    /// a hinged door, where a door would swing into other fittings.
    public var walkIn: Bool?

    public init(kind: Kind, width: Double? = nil, depth: Double? = nil, height: Double? = nil, screen: ScreenSide? = nil, walkIn: Bool? = nil) {
        let d = kind.defaultSize
        self.walkIn = walkIn
        self.screen = screen
        self.kind = kind
        self.width = width ?? d.width
        self.depth = depth ?? d.depth
        self.height = height ?? d.height
    }

    /// The outline of a rounded front: straight back corners, a half-ellipse at the front.
    func roundedFront(inset: Double = 0, segments: Int = 12) -> [Vec2] {
        let cx = width / 2, r = width / 2 - inset
        let ry = min(depth - 2 * inset, r * 1.1)
        var pts = [Vec2(cx + r, depth - inset), Vec2(cx - r, depth - inset)]
        // From the left side round the front to the right side, about (cx, inset + ry).
        for k in 0...segments {
            let a = Double.pi + Double.pi * Double(k) / Double(segments)
            pts.append(Vec2(cx + r * cos(a), inset + ry + ry * sin(a)))
        }
        return pts
    }

    /// Plan symbol: rings drawn as thin outlines (outer shape, and the inside of a tub,
    /// basin or tray).
    public var planRings: [[Vec2]] {
        let rect = { (i: Double) in [Vec2(i, i), Vec2(self.width - i, i), Vec2(self.width - i, self.depth - i), Vec2(i, self.depth - i)] }
        switch kind {
        case .toilet:
            return [roundedFront(), [Vec2(30, depth - 120), Vec2(width - 30, depth - 120), Vec2(width - 30, depth), Vec2(30, depth)]]
        case .washbasin where isVanity:
            let bw = min(560.0, width - 100), bx = (width - bw) / 2
            return [rect(0), [Vec2(bx, 70), Vec2(bx + bw, 70), Vec2(bx + bw, depth - 90), Vec2(bx, depth - 90)]]
        case .washbasin:
            return [rect(0), roundedFront(inset: 60)]
        case .bathtub:
            return [rect(0), rect(70)]
        case .shower:
            var rings = [rect(0), [Vec2(width / 2 - 40, depth / 2 - 40), Vec2(width / 2 + 40, depth / 2 - 40), Vec2(width / 2 + 40, depth / 2 + 40), Vec2(width / 2 - 40, depth / 2 + 40)]]
            if let (a, b) = screenLine {
                let len = a.distance(to: b), d = (b - a) / len, n = d.perpendicular * 4
                let spans: [(Double, Double)] = walkIn == true ? [(0, (len - 600) / 2), ((len + 600) / 2, len)] : [(0, len)]
                for (s0, s1) in spans { rings.append([a + d * s0 - n, a + d * s1 - n, a + d * s1 + n, a + d * s0 + n]) }
            }
            return rings
        }
    }

    /// A washbasin 800 or wider is a vanity: a wall-hung drawer unit with a basin top.
    public var isVanity: Bool { kind == .washbasin && width >= 800 }

    /// The glass screen's line (from the wall end to the free end), in local coordinates.
    public var screenLine: (Vec2, Vec2)? {
        guard kind == .shower, let side = screen else { return nil }
        switch side {
        case .front: return (Vec2(0, 4), Vec2(width, 4))
        case .left: return (Vec2(4, depth), Vec2(4, 0))
        case .right: return (Vec2(width - 4, depth), Vec2(width - 4, 0))
        }
    }
}

public enum SanitaryGenerator {
    /// Slot 0 porcelain/enamel, slot 1 fittings (flush plate, tap, drain, shower head).
    public static func mesh(_ s: SanitarySpec) -> TriMesh {
        var porcelain = TriMesh(), fittings = TriMesh(), m3 = TriMesh()
        func prism(_ ring: [Vec2], _ z0: Double, _ z1: Double, into m: inout TriMesh) {
            m.append(TriMesh.extrude(Polygon2(outer: ring).normalized(), on: Plane(origin: Vec3(0, 0, z0), normal: .unitZ), height: z1 - z0))
        }
        switch s.kind {
        case .toilet:
            // Wall-hung bowl, seat and lid on top; flush plate on the wall above.
            prism(s.roundedFront(), s.height - 190, s.height - 30, into: &porcelain)
            prism(s.roundedFront(inset: 8), s.height - 30, s.height, into: &porcelain)
            fittings.append(TriMesh.box(origin: Vec3(s.width / 2 - 120, s.depth - 12, 1000), size: Vec3(240, 12, 160)))
        case .washbasin where s.isVanity:
            // Wall-hung vanity: a drawer unit (slot 3) 480 high under a 20 mm top with an inset
            // basin, tap at the back.
            var unit = TriMesh()
            unit.append(TriMesh.box(origin: Vec3(0, 0, s.height - 500), size: Vec3(s.width, s.depth, 480)))
            m3.append(unit)
            porcelain.append(TriMesh.box(origin: Vec3(0, 0, s.height - 20), size: Vec3(s.width, s.depth, 20)))
            let bw = min(560.0, s.width - 100)
            fittings.append(TriMesh.box(origin: Vec3(s.width / 2 - bw / 2, 70, s.height - 2), size: Vec3(bw, s.depth - 160, 4)))
            fittings.append(TriMesh.box(origin: Vec3(s.width / 2 - 20, s.depth - 70, s.height), size: Vec3(40, 40, 180)))
            fittings.append(TriMesh.box(origin: Vec3(s.width / 2 - 15, s.depth - 170, s.height + 150), size: Vec3(30, 110, 25)))
            fittings.append(TriMesh.box(origin: Vec3(s.width / 2 - 150, -18, s.height - 260), size: Vec3(300, 18, 20)))   // drawer pull
        case .washbasin:
            // Basin with a rounded front on a wall bracket, tap at the back.
            prism(s.roundedFront(), s.height - 140, s.height, into: &porcelain)
            fittings.append(TriMesh.box(origin: Vec3(s.width / 2 - 20, s.depth - 90, s.height), size: Vec3(40, 40, 160)))
            fittings.append(TriMesh.box(origin: Vec3(s.width / 2 - 15, s.depth - 190, s.height + 130), size: Vec3(30, 110, 25)))
        case .bathtub:
            // Panelled tub: rim all round, a bottom 150 above the floor, the inside open.
            let r = 70.0
            porcelain.append(TriMesh.box(origin: Vec3(0, 0, 0), size: Vec3(s.width, r, s.height)))
            porcelain.append(TriMesh.box(origin: Vec3(0, s.depth - r, 0), size: Vec3(s.width, r, s.height)))
            porcelain.append(TriMesh.box(origin: Vec3(0, r, 0), size: Vec3(r, s.depth - 2 * r, s.height)))
            porcelain.append(TriMesh.box(origin: Vec3(s.width - r, r, 0), size: Vec3(r, s.depth - 2 * r, s.height)))
            porcelain.append(TriMesh.box(origin: Vec3(r, r, 0), size: Vec3(s.width - 2 * r, s.depth - 2 * r, 150)))
            fittings.append(TriMesh.box(origin: Vec3(s.width - r - 60, s.depth / 2 - 15, 150), size: Vec3(40, 30, 4)))
            fittings.append(TriMesh.box(origin: Vec3(s.width - 40, s.depth / 2 - 20, s.height + 100), size: Vec3(40, 40, 120)))
        case .shower:
            // Low tray with a drain; a head on the wall at 2100.
            porcelain.append(TriMesh.box(origin: .zero, size: Vec3(s.width, s.depth, s.height)))
            fittings.append(TriMesh.box(origin: Vec3(s.width / 2 - 40, s.depth / 2 - 40, s.height), size: Vec3(80, 80, 2)))
            fittings.append(TriMesh.box(origin: Vec3(s.width / 2 - 12, s.depth - 24, 900), size: Vec3(24, 24, 1300)))
            fittings.append(TriMesh.box(origin: Vec3(s.width / 2 - 110, s.depth - 260, 2150), size: Vec3(220, 220, 15)))
        }
        // Glass screen: a fixed pane from the wall and a hinged door pane (about 700 wide)
        // at the free end, 8 mm glass 2000 high on the tray, a thin steel profile at the wall.
        var glass = TriMesh()
        if let (a, b) = s.screenLine {
            let len = a.distance(to: b), dir = (b - a) / len, n = dir.perpendicular
            func pane(_ s0: Double, _ s1: Double, _ off: Double, _ z0: Double, _ z1: Double, into m: inout TriMesh, thick: Double = 8) {
                let p0 = a + dir * s0 + n * off, p1 = a + dir * s1 + n * off
                let h = n * (thick / 2)
                m.append(TriMesh.extrude(Polygon2(outer: [p0 - h, p1 - h, p1 + h, p0 + h]).normalized(), on: Plane(origin: Vec3(0, 0, z0), normal: .unitZ), height: z1 - z0))
            }
            let z0 = s.height + 5, z1 = s.height + 2000
            pane(0, 20, 0, z0, z1, into: &fittings, thick: 20)                         // wall profile
            if s.walkIn == true {
                let side = (len - 600) / 2
                pane(0, side, 0, z0, z1, into: &glass)
                pane(len - side, len, 0, z0, z1, into: &glass)
                pane(len - 20, len, 0, z0, z1, into: &fittings, thick: 20)
            } else {
                let door = min(700, max(0, len - 200)), fixed = len - door
                if fixed > 10 { pane(0, fixed - 5, 0, z0, z1, into: &glass) }
                pane(fixed, len, 0, z0, z1, into: &glass)
                pane(fixed + 30, fixed + 50, 14, z0 + 900, z0 + 1200, into: &fittings, thick: 12)   // door handle
            }
        }
        var m = TriMesh()
        m.append(porcelain, slot: 0)
        m.append(fittings, slot: 1)
        m.append(glass, slot: 2)
        m.append(m3, slot: 3)
        return m
    }

    public static func snapPoints(_ s: SanitarySpec) -> [Vec3] {
        [Vec3(0, s.depth, 0), Vec3(s.width, s.depth, 0), Vec3(s.width / 2, 0, s.height)]
    }
}
