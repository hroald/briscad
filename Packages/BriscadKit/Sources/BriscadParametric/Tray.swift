import BriscadCore
import BriscadGeometry
import Foundation

/// A solid-wood tray laid across a bathtub (or any opening): one board with flat-bottomed
/// pockets routed into its top for bottles, cans, a glass and a mug, and two stop cleats
/// under it that sit just inside the opening so the tray can neither slide sideways nor drop
/// in. Local frame: x along the tray (0 … length), y across it with the front edge (the bather's
/// side) at y = 0, the board's underside at z = 0 (the cleats hang below it).
///
/// Material slots: 0 wood, 1 rubber bumpers, 2 contents shown in the pockets (cans, mug),
/// 3 glass.
public struct TraySpec: Codable, Sendable, Equatable, Hashable {
    public struct Pocket: Codable, Sendable, Equatable, Hashable {
        public enum Holds: String, Codable, Sendable, CaseIterable {
            case can, bottle, glass, mug, pitcher, tablet
            public var title: String {
                switch self {
                case .can: "Boks"
                case .bottle: "Flaske"
                case .glass: "Glass"
                case .mug: "Krus"
                case .pitcher: "Mugge"
                case .tablet: "Nettbrett"
                }
            }
        }
        public var holds: Holds
        /// Pocket centre on the top face.
        public var center: Vec2
        public var diameter: Double
        /// A slot out of the pocket for a mug's handle: its direction (radians from +x), width
        /// and how far from the centre it reaches. Nil: a round pocket.
        public var notchAngle: Double?
        public var notchWidth: Double
        public var notchReach: Double
        /// A slot rather than a round pocket (a tablet stand): its length along x; `diameter`
        /// is its width. Cut leaning back by `slotLean` degrees so the tablet reclines.
        public var slotLength: Double?
        public var slotLean: Double?

        public init(_ holds: Holds, at center: Vec2, diameter: Double, notchAngle: Double? = nil, notchWidth: Double = 26, notchReach: Double = 0,
                    slotLength: Double? = nil, slotLean: Double? = nil) {
            self.slotLength = slotLength
            self.slotLean = slotLean
            self.holds = holds
            self.center = center
            self.diameter = diameter
            self.notchAngle = notchAngle
            self.notchWidth = notchWidth
            self.notchReach = notchReach
        }

        /// Outline of the pocket (counter-clockwise).
        public var outline: [Vec2] {
            let r = diameter / 2, n = 64
            if let len = slotLength {
                // Stadium: the router bit's round ends.
                return Shapes.roundedRect(center.x - len / 2, center.y - r, center.x + len / 2, center.y + r, r - 0.01, seg: 8)
            }
            guard let a = notchAngle, notchReach > r else { return Shapes.circle(center, r, n) }
            // Circle with a straight slot: walk the arc outside the slot, then the slot's end.
            let half = asin(min(0.99, notchWidth / 2 / r))
            let dir = Vec2(cos(a), sin(a)), side = dir.perpendicular
            var pts: [Vec2] = [center + dir * notchReach - side * (notchWidth / 2)]
            pts.append(center + dir * notchReach + side * (notchWidth / 2))
            for k in 0...n {
                let t = a + half + (2 * Double.pi - 2 * half) * Double(k) / Double(n)
                pts.append(center + Vec2(cos(t), sin(t)) * r)
            }
            return pts
        }
    }

    /// How the tray is built.
    public enum Style: String, Codable, Sendable, CaseIterable {
        /// One solid board with flat-bottomed pockets routed into its top.
        case routed
        /// Two glued layers: a top layer with the holes drilled or jigsawn through, on a thinner
        /// bottom layer (no router needed).
        case laminated
        /// Slats with open gaps on the stop cleats (water runs off), the drinks held by raised
        /// strips with holes through them.
        case slatted
        /// A flat board with a raised rail round its edge like a serving tray, the drinks held by
        /// strips with holes inside it.
        case gallery
        /// A chunky framed plank: front and back frame rails standing a few mm proud of a centre
        /// panel with the pockets routed in it, and end pieces that drop down outside the tub's
        /// rim to stop it sliding (no cleats inside).
        case framed
        public var title: String {
            switch self {
            case .routed: "Frest brett"
            case .laminated: "Limt i to lag"
            case .slatted: "Lameller"
            case .gallery: "Brett med kant"
            case .framed: "Rammebrett med endestykker"
            }
        }
    }

    public var style: Style
    public var length: Double
    public var depth: Double
    public var thickness: Double
    /// Slatted: number of slats and the gap between them.
    public var slatCount: Int
    public var slatGap: Double
    /// Slatted and gallery: thickness of the holder strips with the holes.
    public var holderThickness: Double
    /// Framed: how far the end pieces hang below the board, and their thickness.
    public var endDrop: Double
    public var endThickness: Double
    /// Gallery: the rail's height above the board and its thickness. Framed: the frame rails'
    /// lip above the centre panel and their width.
    public var railHeight: Double
    public var railThickness: Double
    /// Corner radius in plan.
    public var cornerRadius: Double
    /// Round-over on the top and bottom edges (router bit radius), drawn as a chamfer.
    public var edgeRadius: Double
    public var pocketDepth: Double
    public var pockets: [Pocket]
    /// Through hole in each pocket so condensation and bath water drain out (0: none).
    public var drainHole: Double
    /// Distance between the stop cleats' outer faces: just under the tub's inside width.
    public var stopSpan: Double
    public var cleatWidth: Double
    public var cleatHeight: Double
    public var cleatLength: Double
    /// Rubber bumpers under the ends where the tray rests on the rim.
    public var bumperDiameter: Double
    public var bumperHeight: Double
    public var material: String
    /// Draw cans, a glass and a mug standing in the pockets (not part of the cut list).
    public var showContents: Bool

    public init(style: Style = .routed, slatCount: Int = 5, slatGap: Double = 8, holderThickness: Double = 18,
                railHeight: Double = 30, railThickness: Double = 15, endDrop: Double = 45, endThickness: Double = 30, length: Double = 620, depth: Double = 280, thickness: Double = 20, cornerRadius: Double = 20, edgeRadius: Double = 3,
                pocketDepth: Double = 10, pockets: [Pocket]? = nil, drainHole: Double = 6, stopSpan: Double = 480,
                cleatWidth: Double = 25, cleatHeight: Double = 20, cleatLength: Double = 200,
                bumperDiameter: Double = 12, bumperHeight: Double = 2.5, material: String = "Eik heltre", showContents: Bool = false) {
        self.style = style
        self.slatCount = max(2, slatCount)
        self.slatGap = slatGap
        self.holderThickness = holderThickness
        self.railHeight = railHeight
        self.railThickness = railThickness
        self.endDrop = endDrop
        self.endThickness = endThickness
        self.length = length
        self.depth = depth
        self.thickness = thickness
        self.cornerRadius = cornerRadius
        self.edgeRadius = edgeRadius
        self.pocketDepth = pocketDepth
        self.pockets = pockets ?? TraySpec.standardPockets(length: length, depth: depth)
        self.drainHole = drainHole
        self.stopSpan = stopSpan
        self.cleatWidth = cleatWidth
        self.cleatHeight = cleatHeight
        self.cleatLength = cleatLength
        self.bumperDiameter = bumperDiameter
        self.bumperHeight = bumperHeight
        self.material = material
        self.showContents = showContents
    }

    /// Four beers (Ø75 takes 0.33 and 0.5 l cans, Ø66, and ordinary bottles) along the back;
    /// a beer pitcher (up to Ø120 at the base) with a slot for its handle, and a glass along the
    /// front, with room for a phone between them.
    public static func standardPockets(length: Double, depth: Double) -> [Pocket] {
        let mid = length / 2, pitch = 95.0
        let back = depth - 65, front = 85.0
        var p = (0..<4).map { i in
            Pocket(i == 1 ? .bottle : .can, at: Vec2(mid + (Double(i) - 1.5) * pitch, back), diameter: 75)
        }
        p.append(Pocket(.pitcher, at: Vec2(mid - 90, front), diameter: 125, notchAngle: .pi, notchWidth: 30, notchReach: 110))
        p.append(Pocket(.glass, at: Vec2(mid + 110, front), diameter: 85))
        return p
    }

    /// Cleat positions: x of their outer faces (left, right).
    public var cleatOuterX: (Double, Double) { ((length - stopSpan) / 2, (length + stopSpan) / 2) }

    /// Bumper centres under the ends (on the rim, outside the cleats).
    public var bumpers: [Vec2] {
        if style == .framed {
            let x0 = endThickness + 35, x1 = length - endThickness - 35
            return [Vec2(x0, 40), Vec2(x0, depth - 40), Vec2(x1, 40), Vec2(x1, depth - 40)]
        }
        let (l, r) = cleatOuterX
        let xl = l / 2, xr = r + (length - r) / 2, y0 = 40.0, y1 = depth - 40
        return [Vec2(xl, y0), Vec2(xl, y1), Vec2(xr, y0), Vec2(xr, y1)]
    }

    /// Where the drinks stand: the pocket floor, or the top of the slats or board.
    public var standZ: Double { style == .routed || style == .laminated || style == .framed ? thickness - pocketDepth : thickness }

    /// Pockets in rows (by their centre's y), front to back.
    public var pocketRows: [[Pocket]] {
        var rows: [[Pocket]] = []
        for p in pockets.sorted(by: { $0.center.y < $1.center.y }) {
            if let last = rows.last?.first, abs(last.center.y - p.center.y) < 5 { rows[rows.count - 1].append(p) } else { rows.append([p]) }
        }
        return rows
    }

    /// Holder strips (slatted, gallery): one per row of pockets, 12 mm of wood round the holes.
    public var holderStrips: [(x0: Double, y0: Double, x1: Double, y1: Double)] {
        let inset = style == .gallery ? railThickness : 0
        return pocketRows.map { row in
            let pts = row.flatMap(\.outline)
            let x0 = max(inset, pts.map(\.x).min()! - 25), x1 = min(length - inset, pts.map(\.x).max()! + 25)
            let y0 = max(inset, pts.map(\.y).min()! - 12), y1 = min(depth - inset, pts.map(\.y).max()! + 12)
            return (x0, y0, x1, y1)
        }
    }

    /// The outline of the board in plan.
    public var outline: [Vec2] { Shapes.roundedRect(0, 0, length, depth, cornerRadius, seg: 8) }
}

public enum TrayGenerator {
    public static func mesh(_ s: TraySpec) -> TriMesh {
        var m = TriMesh()
        let t = s.thickness
        let floor = t - s.pocketDepth
        // The board: a solid layer under the pockets (with the drain holes) and the pocketed
        // layer on it. The edge round-over is left to the drawing's notes.
        let drains = s.drainHole > 0 ? s.pockets.map { Shapes.circle($0.center, s.drainHole / 2, 16) } : []
        func slab(_ outline: [Vec2], holes: [[Vec2]] = [], z: Double, h: Double) -> TriMesh {
            TriMesh.extrude(Polygon2(outer: outline, holes: holes).normalized(), on: Plane(origin: Vec3(0, 0, z), normal: .unitZ), height: h)
        }
        func strips(at z: Double) {
            for (i, st) in s.holderStrips.enumerated() {
                let inside = s.pockets.filter { $0.center.x > st.x0 && $0.center.x < st.x1 && $0.center.y > st.y0 && $0.center.y < st.y1 }
                let piece = slab(Shapes.roundedRect(st.x0, st.y0, st.x1, st.y1, 10, seg: 4), holes: inside.map(\.outline), z: z, h: s.holderThickness)
                m.appendPart(piece, name: "Holderlist \(i + 1)", length: st.x1 - st.x0, width: st.y1 - st.y0, thickness: s.holderThickness, material: s.material,
                             note: "\(inside.count) hull tvers gjennom")
            }
        }
        switch s.style {
        case .routed:
            // A solid layer under the pockets (with the drain holes) and the pocketed layer on
            // it, one board. The edge round-over is left to the drawing's notes.
            var board = slab(s.outline, holes: drains, z: 0, h: floor)
            board.append(slab(s.outline, holes: s.pockets.map(\.outline), z: floor, h: t - floor))
            m.appendPart(board, name: "Brett", length: s.length, width: s.depth, thickness: s.thickness, material: s.material,
                         note: "\(s.pockets.count) lommer \(Int(s.pocketDepth)) mm dype, kantfres r\(Int(s.edgeRadius))")
        case .laminated:
            m.appendPart(slab(s.outline, holes: drains, z: 0, h: floor), name: "Bunnlag", length: s.length, width: s.depth, thickness: floor,
                         material: s.material, note: "dreneringshull Ø\(Int(s.drainHole))")
            m.appendPart(slab(s.outline, holes: s.pockets.map(\.outline), z: floor, h: t - floor), name: "Topplag", length: s.length, width: s.depth,
                         thickness: t - floor, material: s.material, note: "\(s.pockets.count) hull tvers gjennom, limes på bunnlaget")
        case .slatted:
            let n = s.slatCount, w = (s.depth - s.slatGap * Double(n - 1)) / Double(n)
            for i in 0..<n {
                let y0 = Double(i) * (w + s.slatGap)
                m.appendPart(slab(Shapes.roundedRect(0, y0, s.length, y0 + w, 6, seg: 3), z: 0, h: t), name: "Lamell \(i + 1)",
                             length: s.length, width: w, thickness: t, material: s.material, note: "skrus fra undersiden i stopplistene")
            }
            strips(at: t)
        case .gallery:
            m.appendPart(slab(s.outline, holes: [Shapes.circle(Vec2(s.railThickness + 12, s.railThickness + 12), 4, 12), Shapes.circle(Vec2(s.length - s.railThickness - 12, s.railThickness + 12), 4, 12)],
                              z: 0, h: t), name: "Bunn", length: s.length, width: s.depth, thickness: t, material: s.material, note: "to dreneringshull i fremkant")
            let r = s.railThickness, top = t + s.railHeight
            m.appendPart(TriMesh.box(origin: Vec3(0, 0, t), size: Vec3(s.length, r, s.railHeight)), name: "Kantlist langside", length: s.length, width: s.railHeight, thickness: r, material: s.material)
            m.appendPart(TriMesh.box(origin: Vec3(0, s.depth - r, t), size: Vec3(s.length, r, s.railHeight)), name: "Kantlist langside", length: s.length, width: s.railHeight, thickness: r, material: s.material)
            for x in [0, s.length - r] {
                m.appendPart(TriMesh.box(origin: Vec3(x, r, t), size: Vec3(r, s.depth - 2 * r, top - t)), name: "Kantlist ende", length: s.depth - 2 * r, width: s.railHeight, thickness: r, material: s.material)
            }
            strips(at: t)
        case .framed:
            let e = s.endThickness, r = s.railThickness, lip = s.railHeight
            let field = [Vec2(e, r), Vec2(s.length - e, r), Vec2(s.length - e, s.depth - r), Vec2(e, s.depth - r)]
            var panel = slab(field, holes: drains, z: 0, h: floor)
            panel.append(slab(field, holes: s.pockets.map(\.outline), z: floor, h: t - floor))
            m.appendPart(panel, name: "Midtfelt", length: s.length - 2 * e, width: s.depth - 2 * r, thickness: t, material: s.material,
                         note: "\(s.pockets.count) lommer \(Int(s.pocketDepth)) mm dype, not/fjær mot rammen")
            for y in [0, s.depth - r] {
                m.appendPart(TriMesh.box(origin: Vec3(e, y, 0), size: Vec3(s.length - 2 * e, r, t + lip)), name: "Rammelist", length: s.length - 2 * e,
                             width: r, thickness: t + lip, material: s.material, note: "\(Int(lip)) mm over midtfeltet")
            }
            for x in [0, s.length - e] {
                m.appendPart(TriMesh.box(origin: Vec3(x, 0, -s.endDrop), size: Vec3(e, s.depth, s.endDrop + t + lip)), name: "Endestykke", length: s.depth,
                             width: s.endDrop + t + lip, thickness: e, material: s.material, note: "henger \(Int(s.endDrop)) mm ned utenfor karkanten")
            }
        }
        // Stop cleats, across the grain under the board.
        let (xl, xr) = s.cleatOuterX, y0 = (s.depth - s.cleatLength) / 2
        for (i, x0) in (s.style == .framed ? [] : [xl, xr - s.cleatWidth]).enumerated() {
            let c = TriMesh.box(origin: Vec3(x0, y0, -s.cleatHeight), size: Vec3(s.cleatWidth, s.cleatLength, s.cleatHeight))
            m.appendPart(c, name: "Stopplist \(i + 1)", length: s.cleatLength, width: s.cleatWidth, thickness: s.cleatHeight, material: s.material,
                         note: "skrus i avlange hull, lim kun midt på")
        }
        var rubber = TriMesh()
        for b in s.bumpers { rubber.append(Shapes.cylinder(b, s.bumperDiameter / 2, -s.bumperHeight, 0, 16)) }
        m.append(rubber, slot: 1)
        if s.showContents { contents(s, into: &m) }
        return m
    }

    /// Cans, a bottle, a mug and a glass standing in the pockets.
    static func contents(_ s: TraySpec, into m: inout TriMesh) {
        var opaque = TriMesh(), glass = TriMesh()
        let z = s.standZ
        for p in s.pockets {
            let c = p.center
            switch p.holds {
            case .can:
                // 0.5 l can: Ø66 × 168 with a necked top.
                opaque.append(Shapes.lathe(c, [(0, z), (25, z), (33, z + 6), (33, z + 150), (27, z + 163), (27, z + 168), (0, z + 168)], 32))
            case .bottle:
                // 0.33 l longneck: Ø60 body, shoulder and neck to 230.
                glass.append(Shapes.lathe(c, [(0, z), (29, z), (30, z + 3), (30, z + 140), (24, z + 165), (13, z + 185), (12, z + 222), (14, z + 228), (0, z + 230)], 32))
            case .glass:
                // A tumbler / beer glass, Ø80 widening to 86, 140 high.
                glass.append(Shapes.lathe(c, [(0, z), (38, z), (40, z + 4), (43, z + 140), (41, z + 140), (36, z + 12), (0, z + 12)], 40))
            case .tablet:
                // An 11" tablet in landscape (250 × 175 × 7), reclining in its slot.
                let lean = (p.slotLean ?? 15) * Double.pi / 180
                let slab = TriMesh.box(origin: Vec3(-125, -3.5, 0), size: Vec3(250, 7, 175))
                opaque.append(slab.transformed(by: .translation(Vec3(c.x, c.y, z)) * .rotation(angle: -lean, axis: .unitX)))
            case .mug, .pitcher:
                // A Ø88 × 95 mug, or a 1.5 l glass beer pitcher Ø118 widening to 130, 220 high,
                // with a handle into the slot.
                let big = p.holds == .pitcher
                let r = big ? 59.0 : 44.0, rt = big ? 65.0 : 44.0, h = big ? 220.0 : 95.0, loopR = big ? 70.0 : 30.0, loopZ = big ? 120.0 : 52.0
                let body = Shapes.lathe(c, [(0, z), (r - 2, z), (r, z + 3), (rt, z + h), (rt - 5, z + h), (r - 5, z + 12), (0, z + 12)], 48)
                if big { glass.append(body) } else { opaque.append(body) }
                if let a = p.notchAngle {
                    let d = Vec2(cos(a), sin(a))
                    // Handle: a loop of short boxes in the plane through the axis.
                    let pts: [(Double, Double)] = (0...24).map { k in
                        let t = -Double.pi / 2 + Double.pi * Double(k) / 24
                        return (r - 2 + (big ? 0.55 : 1) * loopR * cos(t) + (big ? 6 : 0), z + loopZ + loopR * sin(t))
                    }
                    for k in 0..<(pts.count - 1) {
                        let (r0, z0) = pts[k], (r1, z1) = pts[k + 1]
                        let a0 = c + d * r0, a1 = c + d * r1
                        let lo = Vec2(min(a0.x, a1.x), min(a0.y, a1.y)) - Vec2(4, 4), hi = Vec2(max(a0.x, a1.x), max(a0.y, a1.y)) + Vec2(4, 4)
                        let zlo = min(z0, z1) - 4, zhi = max(z0, z1) + 4
                        let seg = TriMesh.box(origin: Vec3(lo.x, lo.y, zlo), size: Vec3(hi.x - lo.x, hi.y - lo.y, zhi - zlo))
                        if big { glass.append(seg) } else { opaque.append(seg) }
                    }
                }
            }
        }
        m.append(opaque, slot: 2)
        m.append(glass, slot: 3)
    }

    public static func snapPoints(_ s: TraySpec) -> [Vec3] {
        [Vec3(0, 0, s.thickness), Vec3(s.length, 0, s.thickness), Vec3(s.length, s.depth, s.thickness), Vec3(0, s.depth, s.thickness)]
            + s.pockets.map { Vec3($0.center.x, $0.center.y, s.thickness) }
    }
}
