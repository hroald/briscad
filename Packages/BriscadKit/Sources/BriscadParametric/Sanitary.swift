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
        case .washbasin:
            return [rect(0), roundedFront(inset: 60)]
        case .bathtub:
            return [rect(0), rect(70)]
        case .shower:
            return [rect(0), [Vec2(width / 2 - 40, depth / 2 - 40), Vec2(width / 2 + 40, depth / 2 - 40), Vec2(width / 2 + 40, depth / 2 + 40), Vec2(width / 2 - 40, depth / 2 + 40)]]
        }
    }
}

public enum SanitaryGenerator {
    /// Slot 0 porcelain/enamel, slot 1 fittings (flush plate, tap, drain, shower head).
    public static func mesh(_ s: SanitarySpec) -> TriMesh {
        var porcelain = TriMesh(), fittings = TriMesh()
        func prism(_ ring: [Vec2], _ z0: Double, _ z1: Double, into m: inout TriMesh) {
            m.append(TriMesh.extrude(Polygon2(outer: ring).normalized(), on: Plane(origin: Vec3(0, 0, z0), normal: .unitZ), height: z1 - z0))
        }
        switch s.kind {
        case .toilet:
            // Wall-hung bowl, seat and lid on top; flush plate on the wall above.
            prism(s.roundedFront(), s.height - 190, s.height - 30, into: &porcelain)
            prism(s.roundedFront(inset: 8), s.height - 30, s.height, into: &porcelain)
            fittings.append(TriMesh.box(origin: Vec3(s.width / 2 - 120, s.depth - 12, 1000), size: Vec3(240, 12, 160)))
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
        var m = TriMesh()
        m.append(porcelain, slot: 0)
        m.append(fittings, slot: 1)
        return m
    }

    public static func snapPoints(_ s: SanitarySpec) -> [Vec3] {
        [Vec3(0, s.depth, 0), Vec3(s.width, s.depth, 0), Vec3(s.width / 2, 0, s.height)]
    }
}
