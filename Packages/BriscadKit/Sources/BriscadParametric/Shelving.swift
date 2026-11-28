import BriscadCore
import BriscadGeometry
import Foundation

/// Wall-hung shelving (stolpe-og-hylle): slim uprights screwed to the wall with long shelves
/// resting on them, running past the end uprights. Local frame like a cabinet: x along the
/// wall, the shelf fronts at y = 0, the wall at y = depth, floor at z = 0.
public struct ShelvingSpec: Codable, Sendable, Equatable, Hashable {
    public var length: Double
    public var height: Double
    public var depth: Double
    public var shelves: Int
    /// Height of the lowest shelf above the floor.
    public var firstShelf: Double
    public var shelfThickness: Double
    public var uprightWidth: Double
    public var uprightDepth: Double
    /// Largest distance between uprights; they are spread evenly.
    public var maxSpan: Double
    /// Shelf overhang past the end uprights.
    public var endOverhang: Double
    public var material: String

    public init(length: Double = 2400, height: Double = 2100, depth: Double = 260, shelves: Int = 5, firstShelf: Double = 300,
                shelfThickness: Double = 28, uprightWidth: Double = 45, uprightDepth: Double = 22, maxSpan: Double = 900,
                endOverhang: Double = 150, material: String = "Eik heltre") {
        self.length = length
        self.height = height
        self.depth = depth
        self.shelves = max(1, shelves)
        self.firstShelf = firstShelf
        self.shelfThickness = shelfThickness
        self.uprightWidth = uprightWidth
        self.uprightDepth = uprightDepth
        self.maxSpan = maxSpan
        self.endOverhang = endOverhang
        self.material = material
    }

    /// Positions (x of the upright centres).
    public var uprights: [Double] {
        let span = length - 2 * endOverhang
        let n = max(1, Int((span / maxSpan).rounded(.up)))
        return (0...n).map { endOverhang + span * Double($0) / Double(n) }
    }

    /// Shelf top heights.
    public var shelfTops: [Double] {
        let top = height - 40
        guard shelves > 1 else { return [firstShelf] }
        return (0..<shelves).map { firstShelf + (top - firstShelf) * Double($0) / Double(shelves - 1) }
    }
}

public enum ShelvingGenerator {
    public static func mesh(_ s: ShelvingSpec) -> TriMesh {
        var m = TriMesh()
        for (i, x) in s.uprights.enumerated() {
            m.appendPart(TriMesh.box(origin: Vec3(x - s.uprightWidth / 2, s.depth - s.uprightDepth, 0), size: Vec3(s.uprightWidth, s.uprightDepth, s.height)),
                         name: "Hyllestolpe \(i + 1)", length: s.height, width: max(s.uprightWidth, s.uprightDepth), thickness: min(s.uprightWidth, s.uprightDepth),
                         material: s.material)
        }
        // Shelves, with a slightly eased front edge (a narrow bevel strip under the front).
        for (i, top) in s.shelfTops.enumerated() {
            let z0 = top - s.shelfThickness
            var shelf = TriMesh.box(origin: Vec3(0, 6, z0), size: Vec3(s.length, s.depth - s.uprightDepth - 6, s.shelfThickness))
            shelf.append(TriMesh.box(origin: Vec3(0, 0, z0 + 6), size: Vec3(s.length, 6, s.shelfThickness - 12)))
            m.appendPart(shelf, name: "Hylle \(i + 1)", length: s.length, width: s.depth - s.uprightDepth, thickness: s.shelfThickness,
                         chamfer: 6, material: s.material)
            // Brackets hidden behind each upright carry the shelf: modelled as a block.
            for x in s.uprights { m.append(TriMesh.box(origin: Vec3(x - 8, s.depth - s.uprightDepth - 160, z0 - 4), size: Vec3(16, 160, 4))) }
        }
        return m
    }

    public static func snapPoints(_ s: ShelvingSpec) -> [Vec3] {
        s.shelfTops.flatMap { [Vec3(0, 0, $0), Vec3(s.length, 0, $0)] }
    }
}
