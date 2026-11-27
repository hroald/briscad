import BriscadCore
import BriscadGeometry
import Foundation

/// A door, window or plain opening in a wall segment.
public struct WallOpening: Codable, Sendable, Equatable, Identifiable {
    public enum Kind: String, Codable, Sendable, CaseIterable {
        case door, window, opening
        public var title: String {
            switch self { case .door: "Dør"; case .window: "Vindu"; case .opening: "Åpning" }
        }
    }

    public var id: UUID
    public var kind: Kind
    /// Index of the centreline segment the opening sits in.
    public var segment: Int
    /// Distance from the segment start to the opening's near edge, mm.
    public var offset: Double
    public var width: Double
    public var height: Double
    /// Bottom of the opening above the wall base, mm.
    public var sill: Double
    /// Door hinge side seen from the wall's left face (direction of drawing).
    public var hinge: Hinge
    /// Doors: opens towards the left face of the wall.
    public var opensToLeft: Bool

    public enum Hinge: String, Codable, Sendable, CaseIterable {
        case left, right
        public var title: String { self == .left ? "Venstre" : "Høyre" }
    }

    public init(id: UUID = UUID(), kind: Kind, segment: Int, offset: Double, width: Double, height: Double, sill: Double,
                hinge: Hinge = .left, opensToLeft: Bool = true) {
        self.id = id
        self.kind = kind
        self.segment = segment
        self.offset = offset
        self.width = width
        self.height = height
        self.sill = sill
        self.hinge = hinge
        self.opensToLeft = opensToLeft
    }

    private enum CodingKeys: String, CodingKey { case id, kind, segment, offset, width, height, sill, hinge, opensToLeft }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        kind = try c.decode(Kind.self, forKey: .kind)
        segment = try c.decode(Int.self, forKey: .segment)
        offset = try c.decode(Double.self, forKey: .offset)
        width = try c.decode(Double.self, forKey: .width)
        height = try c.decode(Double.self, forKey: .height)
        sill = try c.decodeIfPresent(Double.self, forKey: .sill) ?? 0
        hinge = try c.decodeIfPresent(Hinge.self, forKey: .hinge) ?? .left
        opensToLeft = try c.decodeIfPresent(Bool.self, forKey: .opensToLeft) ?? true
    }

    public static func door(segment: Int, offset: Double, width: Double = 900, height: Double = 2100) -> WallOpening {
        WallOpening(kind: .door, segment: segment, offset: offset, width: width, height: height, sill: 0)
    }

    public static func window(segment: Int, offset: Double, width: Double = 1200, height: Double = 1200, sill: Double = 900) -> WallOpening {
        WallOpening(kind: .window, segment: segment, offset: offset, width: width, height: height, sill: sill)
    }

    /// Glass area for daylight rules, mm².
    public var glassArea: Double { kind == .window ? width * height : 0 }
}

/// A wall run: a centreline polyline with thickness, height and openings.
/// Points are in the owning entity's local XY plane at `baseZ`.
public struct WallSpec: Codable, Sendable, Equatable {
    public enum Justification: String, Codable, Sendable, CaseIterable {
        case center, left, right
        public var title: String {
            switch self { case .center: "Senter"; case .left: "Venstre"; case .right: "Høyre" }
        }
    }

    public var points: [Vec2]
    public var closed: Bool
    public var thickness: Double
    public var height: Double
    public var baseZ: Double
    public var justification: Justification
    public var openings: [WallOpening]
    /// Catalog id of the construction (studs, cladding); used by quantities.
    public var construction: String?
    /// Exterior (yttervegg) or interior (innervegg). Drives rules and quantities.
    public var isExterior: Bool

    public init(points: [Vec2], closed: Bool = false, thickness: Double = 100, height: Double = 2400,
                baseZ: Double = 0, justification: Justification = .center, openings: [WallOpening] = [],
                construction: String? = nil, isExterior: Bool = false) {
        self.points = points
        self.closed = closed
        self.thickness = thickness
        self.height = height
        self.baseZ = baseZ
        self.justification = justification
        self.openings = openings
        self.construction = construction
        self.isExterior = isExterior
    }

    private enum CodingKeys: String, CodingKey { case points, closed, thickness, height, baseZ, justification, openings, construction, isExterior }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        points = try c.decode([Vec2].self, forKey: .points)
        closed = try c.decodeIfPresent(Bool.self, forKey: .closed) ?? false
        thickness = try c.decodeIfPresent(Double.self, forKey: .thickness) ?? 100
        height = try c.decodeIfPresent(Double.self, forKey: .height) ?? 2400
        baseZ = try c.decodeIfPresent(Double.self, forKey: .baseZ) ?? 0
        justification = try c.decodeIfPresent(Justification.self, forKey: .justification) ?? .center
        openings = try c.decodeIfPresent([WallOpening].self, forKey: .openings) ?? []
        construction = try c.decodeIfPresent(String.self, forKey: .construction)
        isExterior = try c.decodeIfPresent(Bool.self, forKey: .isExterior) ?? false
    }

    public var segmentCount: Int { closed ? points.count : max(0, points.count - 1) }

    public func segment(_ i: Int) -> (a: Vec2, b: Vec2) {
        (points[i], points[(i + 1) % points.count])
    }

    public func segmentLength(_ i: Int) -> Double {
        let s = segment(i)
        return s.a.distance(to: s.b)
    }

    public var totalLength: Double { (0..<segmentCount).reduce(0) { $0 + segmentLength($1) } }

    /// Offsets of the left and right faces from the centreline (positive = left).
    public var faceOffsets: (left: Double, right: Double) {
        switch justification {
        case .center: (thickness / 2, -thickness / 2)
        case .left: (0, -thickness)
        case .right: (thickness, 0)
        }
    }

    public var isValid: Bool { points.count >= 2 && thickness > 0 && height > 0 }
}
