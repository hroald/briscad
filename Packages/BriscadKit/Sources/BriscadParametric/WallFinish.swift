import BriscadCore
import BriscadGeometry
import Foundation

/// A wall finish (tiles, panelling, paint layer) lining a room's walls on the inside: a thin
/// layer along the room outline from `baseZ` up to `height`, with the room's doors and
/// windows cut out. Not a wall: it takes no part in room detection or the rules.
public struct WallFinishSpec: Codable, Sendable, Equatable, Hashable {
    /// Room outline, anticlockwise (the room on the left), at the walls' faces.
    public var outline: [Vec2]
    public var baseZ: Double
    public var height: Double
    public var thickness: Double
    /// Cut-outs: segment index of the outline, offset along it, width, sill and height.
    public var openings: [WallOpening]
    /// What is put up, for the quantities (e.g. "Veggflis 30×60").
    public var finishName: String?

    public init(outline: [Vec2], baseZ: Double = 0, height: Double = 2400, thickness: Double = 8, openings: [WallOpening] = [], finishName: String? = nil) {
        self.outline = outline
        self.baseZ = baseZ
        self.height = height
        self.thickness = thickness
        self.openings = openings
        self.finishName = finishName
    }

    /// The layer as a closed thin wall whose outer face lies on the room outline.
    public var wall: WallSpec {
        let n = outline.count
        var pts: [Vec2] = []
        let d = thickness / 2
        for i in 0..<n {
            let p = outline[i], a = outline[(i + n - 1) % n], b = outline[(i + 1) % n]
            let n0 = (p - a).normalized.perpendicular, n1 = (b - p).normalized.perpendicular
            let k = 1 + n0.dot(n1)
            pts.append(k > 1e-6 ? p + (n0 + n1) * (d / k) : p + n1 * d)
        }
        var w = WallSpec(points: pts, closed: true, thickness: thickness, height: height, baseZ: baseZ)
        w.openings = openings.map { var o = $0; o.kind = .opening; return o }
        return w
    }

    /// Finished area in m² (outline length × height minus the cut-outs).
    public var area: Double {
        let n = outline.count
        guard n >= 3 else { return 0 }
        var length = 0.0
        for i in 0..<n { length += outline[i].distance(to: outline[(i + 1) % n]) }
        let gross = length * height
        let holes = openings.reduce(0.0) { acc, o in
            let top = min(height, o.sill + o.height), bottom = max(0, o.sill)
            return acc + o.width * max(0, top - bottom)
        }
        return max(0, gross - holes) / 1_000_000
    }
}

public enum WallFinishGenerator {
    public static func mesh(_ spec: WallFinishSpec) -> TriMesh {
        guard spec.outline.count >= 3 else { return TriMesh() }
        var m = WallGenerator.generate(spec.wall).mesh.filteringSlots { $0 <= 2 }
        m.setSlot(0)
        return m
    }
}
