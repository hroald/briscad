import BriscadCore
import BriscadGeometry
import Foundation

/// Outline of an opening. Dimensions come from the opening's width and height.
public enum OpeningShape: Codable, Sendable, Equatable, Hashable {
    case rectangle
    /// Sloped top, e.g. under a roof: heights of the left and right jambs.
    case trapezoid(leftHeight: Double, rightHeight: Double)
    /// Gable window: apex at `apex` × width from the left (0.5 = centred).
    case triangle(apex: Double)
    case circle
    /// Rectangle with a semicircular top.
    case arch
    /// Pentagon following a roof: jamb heights left and right, peak at `peak` × width.
    case gable(leftHeight: Double, rightHeight: Double, peak: Double)

    public var title: String {
        switch self {
        case .rectangle: "Rektangel"
        case .trapezoid: "Trapes"
        case .triangle: "Trekant"
        case .circle: "Rund"
        case .arch: "Bue"
        case .gable: "Gavl"
        }
    }

    public static let allBasic: [OpeningShape] = [
        .rectangle, .trapezoid(leftHeight: 1000, rightHeight: 600), .triangle(apex: 0.5), .circle, .arch,
        .gable(leftHeight: 600, rightHeight: 600, peak: 0.5),
    ]

    /// Counter-clockwise outline in (s, z) coordinates: s along the wall from the opening's
    /// left edge, z up from its bottom.
    public func outline(width w: Double, height h: Double) -> [Vec2] {
        switch self {
        case .rectangle:
            return [Vec2(0, 0), Vec2(w, 0), Vec2(w, h), Vec2(0, h)]
        case .trapezoid(let l, let r):
            return [Vec2(0, 0), Vec2(w, 0), Vec2(w, min(r, h)), Vec2(0, min(l, h))]
        case .triangle(let apex):
            return [Vec2(0, 0), Vec2(w, 0), Vec2(w * min(max(apex, 0), 1), h)]
        case .circle:
            let n = 32
            let cx = w / 2, cz = h / 2
            return (0..<n).map { i in
                let a = Double(i) / Double(n) * 2 * .pi
                return Vec2(cx + cos(a) * w / 2, cz + sin(a) * h / 2)
            }
        case .arch:
            let r = min(w / 2, h / 2)
            let base = h - r
            var pts = [Vec2(0, 0), Vec2(w, 0), Vec2(w, base)]
            let n = 16
            for i in 1..<n {
                let a = Double(i) / Double(n) * .pi
                pts.append(Vec2(w / 2 + cos(a) * w / 2, base + sin(a) * r))
            }
            pts.append(Vec2(0, base))
            return pts
        case .gable(let l, let r, let peak):
            return [Vec2(0, 0), Vec2(w, 0), Vec2(w, min(r, h)), Vec2(w * min(max(peak, 0), 1), h), Vec2(0, min(l, h))]
        }
    }

    public func area(width w: Double, height h: Double) -> Double {
        abs(Polygon2.signedArea(outline(width: w, height: h)))
    }
}

/// A door, window or plain opening in a wall segment.
public struct WallOpening: Codable, Sendable, Equatable, Hashable, Identifiable {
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
    public var shape: OpeningShape
    /// Vertical frame bars, measured from the opening's start along the wall.
    public var mullions: [Double]
    /// Horizontal frame bars, measured up from the sill.
    public var transoms: [Double]
    /// Width of the frame bars (depth is twice this).
    public var barWidth: Double
    /// Doors: how far the leaf stands open, degrees (0 = closed).
    public var openAngle: Double
    /// Doors: a glazed leaf (frame of stiles and rails round a pane) instead of a solid one.
    public var glazed: Bool = false

    public enum Hinge: String, Codable, Sendable, CaseIterable {
        case left, right
        public var title: String { self == .left ? "Venstre" : "Høyre" }
    }

    public init(id: UUID = UUID(), kind: Kind, segment: Int, offset: Double, width: Double, height: Double, sill: Double,
                hinge: Hinge = .left, opensToLeft: Bool = true, shape: OpeningShape = .rectangle,
                mullions: [Double] = [], transoms: [Double] = [], barWidth: Double = 50, openAngle: Double = 0) {
        self.mullions = mullions
        self.transoms = transoms
        self.barWidth = barWidth
        self.openAngle = openAngle
        self.id = id
        self.kind = kind
        self.segment = segment
        self.offset = offset
        self.width = width
        self.height = height
        self.sill = sill
        self.hinge = hinge
        self.opensToLeft = opensToLeft
        self.shape = shape
    }

    private enum CodingKeys: String, CodingKey { case id, kind, segment, offset, width, height, sill, hinge, opensToLeft, shape, mullions, transoms, barWidth, openAngle, glazed }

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
        shape = try c.decodeIfPresent(OpeningShape.self, forKey: .shape) ?? .rectangle
        mullions = try c.decodeIfPresent([Double].self, forKey: .mullions) ?? []
        transoms = try c.decodeIfPresent([Double].self, forKey: .transoms) ?? []
        barWidth = try c.decodeIfPresent(Double.self, forKey: .barWidth) ?? 50
        openAngle = try c.decodeIfPresent(Double.self, forKey: .openAngle) ?? 0
        glazed = try c.decodeIfPresent(Bool.self, forKey: .glazed) ?? false
    }

    public static func door(segment: Int, offset: Double, width: Double = 900, height: Double = 2100) -> WallOpening {
        WallOpening(kind: .door, segment: segment, offset: offset, width: width, height: height, sill: 0)
    }

    public static func window(segment: Int, offset: Double, width: Double = 1200, height: Double = 1200, sill: Double = 900) -> WallOpening {
        WallOpening(kind: .window, segment: segment, offset: offset, width: width, height: height, sill: sill)
    }

    /// Glass area for daylight rules, mm².
    public var glassArea: Double { kind == .window ? shape.area(width: width, height: height) : 0 }

    /// Outline in (s, z) wall coordinates, counter-clockwise.
    public var outline: [Vec2] { shape.outline(width: width, height: height) }
}

/// A wall run: a centreline polyline with thickness, height and openings.
/// Points are in the owning entity's local XY plane at `baseZ`.
public struct WallSpec: Codable, Sendable, Equatable, Hashable {
    public enum Justification: String, Codable, Sendable, CaseIterable, Hashable {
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
    /// Gable profiles per segment index: the top edge rises from `height` at both ends
    /// to `ridgeHeight` at `ridgeOffset` along the segment.
    public var gables: [Int: Gable]
    /// Sketch line id per segment when the wall was generated from a sketch.
    public var sketchLines: [UUID]?

    public struct Gable: Codable, Sendable, Equatable, Hashable {
        public var ridgeOffset: Double
        public var ridgeHeight: Double
        public init(ridgeOffset: Double, ridgeHeight: Double) {
            self.ridgeOffset = ridgeOffset
            self.ridgeHeight = ridgeHeight
        }
    }

    /// Height of the wall top at distance `s` along segment `i` (above baseZ).
    public func topHeight(segment i: Int, at s: Double) -> Double {
        guard let g = gables[i], g.ridgeHeight > height else { return height }
        let len = segmentLength(i)
        guard len > 0 else { return height }
        if s <= g.ridgeOffset {
            return g.ridgeOffset > 0 ? height + (g.ridgeHeight - height) * (s / g.ridgeOffset) : g.ridgeHeight
        }
        let rest = len - g.ridgeOffset
        return rest > 0 ? g.ridgeHeight - (g.ridgeHeight - height) * ((s - g.ridgeOffset) / rest) : g.ridgeHeight
    }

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
        self.gables = [:]
        self.sketchLines = nil
    }

    private enum CodingKeys: String, CodingKey { case points, closed, thickness, height, baseZ, justification, openings, construction, isExterior, gables, sketchLines }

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
        let g = try c.decodeIfPresent([String: Gable].self, forKey: .gables) ?? [:]
        gables = Dictionary(uniqueKeysWithValues: g.compactMap { k, v in Int(k).map { ($0, v) } })
        sketchLines = try c.decodeIfPresent([UUID].self, forKey: .sketchLines)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(points, forKey: .points)
        try c.encode(closed, forKey: .closed)
        try c.encode(thickness, forKey: .thickness)
        try c.encode(height, forKey: .height)
        try c.encode(baseZ, forKey: .baseZ)
        try c.encode(justification, forKey: .justification)
        try c.encode(openings, forKey: .openings)
        try c.encodeIfPresent(construction, forKey: .construction)
        try c.encode(isExterior, forKey: .isExterior)
        if !gables.isEmpty { try c.encode(Dictionary(uniqueKeysWithValues: gables.map { (String($0.key), $0.value) }), forKey: .gables) }
        try c.encodeIfPresent(sketchLines, forKey: .sketchLines)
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
