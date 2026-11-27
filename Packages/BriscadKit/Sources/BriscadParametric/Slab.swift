import BriscadCore
import BriscadGeometry
import Foundation

/// A floor (or ceiling) slab: an outline with holes for stairs and voids. `topZ` is the
/// finished floor level; the slab hangs below it.
public struct SlabSpec: Codable, Sendable, Equatable, Hashable {
    public enum Construction: String, Codable, Sendable, CaseIterable, Identifiable {
        case joists, concrete, worktop, finish
        public var id: String { rawValue }
        public var title: String {
            switch self {
            case .joists: "Bjelkelag"
            case .concrete: "Betongplate"
            case .worktop: "Benkeplate"
            case .finish: "Gulvbelegg"
            }
        }
    }

    public var outline: [Vec2]
    public var holes: [[Vec2]]
    public var thickness: Double
    public var topZ: Double
    public var construction: Construction
    /// Floor finishes: what is laid (for the quantities), e.g. "Parkett eik fiskebein".
    public var finishName: String?

    public init(outline: [Vec2], holes: [[Vec2]] = [], thickness: Double = 300, topZ: Double = 0, construction: Construction = .joists) {
        self.outline = outline
        self.holes = holes
        self.thickness = thickness
        self.topZ = topZ
        self.construction = construction
    }

    public var polygon: Polygon2 { Polygon2(outer: outline, holes: holes).normalized() }
    public var area: Double { polygon.area }
    public var isValid: Bool { outline.count >= 3 && thickness > 0 }
}

public enum SlabGenerator {
    public static func mesh(_ spec: SlabSpec) -> TriMesh {
        guard spec.isValid else { return TriMesh() }
        let plane = Plane(origin: Vec3(0, 0, spec.topZ - spec.thickness), normal: .unitZ)
        var m = TriMesh.extrude(spec.polygon, on: plane, height: spec.thickness)
        m.assignSlotsByNormal(up: 0, down: 1, side: 2)   // floor, ceiling, edge
        // Edges round openings (stair wells, voids) face the inside: slot 3.
        let holes = spec.polygon.holes.map { Polygon2(outer: $0) }
        if !holes.isEmpty {
            for t in 0..<m.triangleCount where m.slot(ofTriangle: t) == 2 {
                let a = m.positions[Int(m.indices[t * 3])], b = m.positions[Int(m.indices[t * 3 + 1])], c = m.positions[Int(m.indices[t * 3 + 2])]
                let centre = Vec2((a.x + b.x + c.x) / 3, (a.y + b.y + c.y) / 3)
                if holes.contains(where: { $0.distanceToBoundary(centre) < 1 }) { m.slots[t] = 3 }
            }
        }
        return m
    }

    public static func snapPoints(_ spec: SlabSpec) -> [Vec3] {
        var out: [Vec3] = []
        for ring in [spec.outline] + spec.holes {
            for p in ring {
                out.append(Vec3(p.x, p.y, spec.topZ))
                out.append(Vec3(p.x, p.y, spec.topZ - spec.thickness))
            }
        }
        return out
    }
}
