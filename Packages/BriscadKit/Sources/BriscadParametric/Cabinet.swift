import BriscadCore
import BriscadGeometry
import Foundation

/// A kitchen or wardrobe cabinet built from sheet panels: carcass, back, shelves,
/// fronts, plinth and (for base cabinets) a worktop piece. Local origin is the front-left
/// corner at floor level; the cabinet extends along +x (width) and +y (depth, towards the wall).
public struct CabinetSpec: Codable, Sendable, Equatable, Hashable {
    public enum Kind: String, Codable, Sendable, CaseIterable, Identifiable {
        case base, drawerBase, sinkBase, hobBase, microwaveBase, dishwasher, washer, dryer, blindCornerLeft, blindCornerRight, wall, tall, fridgeTall, freezerTall, ovenTowerSingle, ovenTower, ovenMicrowaveTower, wardrobe, filler, endPanel
        public var id: String { rawValue }
        public var title: String {
            switch self {
            case .base: "Benkeskap"
            case .drawerBase: "Skuffeskap"
            case .sinkBase: "Oppvaskskap med vask"
            case .hobBase: "Skuffeskap med platetopp og avtrekk"
            case .microwaveBase: "Benkeskap med innbyggingsmikro"
            case .dishwasher: "Integrert oppvaskmaskin"
            case .washer: "Vaskemaskin under benk"
            case .dryer: "Tørketrommel under benk"
            case .fridgeTall: "Høyskap integrert kjøleskap"
            case .freezerTall: "Høyskap integrert fryseskap"
            case .ovenTowerSingle: "Høyskap med ovn"
            case .blindCornerLeft: "Hjørneskap (blind venstre)"
            case .blindCornerRight: "Hjørneskap (blind høyre)"
            case .wall: "Overskap"
            case .tall: "Høyskap"
            case .ovenTower: "Høyskap med to ovner"
            case .ovenMicrowaveTower: "Høyskap med ovn og mikro"
            case .wardrobe: "Garderobeskap"
            case .filler: "Passbit"
            case .endPanel: "Dekkside"
            }
        }
        public var isTall: Bool { self == .tall || self == .wardrobe || self == .fridgeTall || self == .freezerTall || self == .ovenTowerSingle || self == .ovenTower || self == .ovenMicrowaveTower }
        /// A free-standing machine under the worktop: no carcass, no front, no plinth.
        public var isUnderCounterMachine: Bool { self == .washer || self == .dryer }
        public var isBlindCorner: Bool { self == .blindCornerLeft || self == .blindCornerRight }
        public var hasApplianceStack: Bool { self == .ovenTowerSingle || self == .ovenTower || self == .ovenMicrowaveTower }
        public var isBase: Bool { self == .base || self == .drawerBase || self == .sinkBase || self == .hobBase || self == .microwaveBase || self == .dishwasher || self == .washer || self == .dryer || self == .blindCornerLeft || self == .blindCornerRight }
    }

    public var kind: Kind
    public var width: Double
    public var depth: Double
    /// Carcass height (excluding plinth and worktop).
    public var height: Double
    public var plinthHeight: Double
    /// Bottom of a wall cabinet above the floor.
    public var mountHeight: Double
    public var panelThickness: Double
    public var backThickness: Double
    public var doors: Int
    public var drawers: Int
    public var shelves: Int
    public var frontGap: Double
    public var worktopThickness: Double
    public var worktopOverhang: Double
    public var hasWorktop: Bool
    public var carcassMaterial: String
    public var frontMaterial: String
    public var worktopMaterial: String
    public var baseZ: Double

    public init(kind: Kind = .base, width: Double = 600, depth: Double? = nil, height: Double? = nil, plinthHeight: Double = 150,
                mountHeight: Double = 1400, panelThickness: Double = 18, backThickness: Double = 6, doors: Int? = nil, drawers: Int? = nil,
                shelves: Int? = nil, frontGap: Double = 3, worktopThickness: Double = 30, worktopOverhang: Double = 20, hasWorktop: Bool? = nil,
                carcassMaterial: String = "Melamin hvit 18 mm", frontMaterial: String = "Front MDF malt 18 mm", worktopMaterial: String = "Benkeplate laminat 30 mm",
                baseZ: Double = 0) {
        self.kind = kind
        self.width = kind.isBlindCorner && width < 900 ? 1180 : width
        self.depth = depth ?? (kind == .wall ? 320 : (kind == .wardrobe ? 600 : 580))
        self.height = height ?? (kind == .wall ? 720 : (kind.isTall ? 2100 : 720))
        self.plinthHeight = kind == .wall ? 0 : plinthHeight
        self.mountHeight = mountHeight
        self.panelThickness = panelThickness
        self.backThickness = backThickness
        self.doors = doors ?? ((kind == .drawerBase || kind == .hobBase || kind == .microwaveBase || kind == .dishwasher) ? 0 : (kind.hasApplianceStack || kind.isBlindCorner ? 1 : (width > 600 ? 2 : 1)))
        self.drawers = drawers ?? ((kind == .drawerBase || kind == .hobBase) ? 3 : (kind.hasApplianceStack || kind == .microwaveBase ? 1 : 0))
        self.shelves = shelves ?? (kind == .wardrobe || kind == .filler || kind == .endPanel ? 0 : nil) ?? (kind == .fridgeTall || kind == .freezerTall ? 0 : nil) ?? (kind == .drawerBase || kind == .hobBase || kind == .sinkBase || kind == .microwaveBase || kind.hasApplianceStack ? 0 : (kind == .tall ? 4 : 1))
        self.frontGap = frontGap
        self.worktopThickness = worktopThickness
        self.worktopOverhang = worktopOverhang
        self.hasWorktop = hasWorktop ?? kind.isBase
        if kind == .filler || kind == .endPanel || kind.isUnderCounterMachine { self.doors = 0; self.drawers = 0; if kind.isUnderCounterMachine { self.shelves = 0 } }
        self.carcassMaterial = carcassMaterial
        self.frontMaterial = frontMaterial
        self.worktopMaterial = worktopMaterial
        self.baseZ = baseZ
    }

    /// Oven tower layout: the lower oven's bottom above the carcass bottom (a base carcass
    /// high, so the oven sits on the worktop line and the drawer below lines up with the base
    /// fronts), and oven height.
    public static let ovenBottom = 720.0
    public static let ovenHeight = 595.0
    public static let microwaveHeight = 382.0
    /// Worktop cut-out for a sink or hob, in cabinet coordinates (x, y from the front).
    public var worktopCutout: (origin: Vec2, size: Vec2)? {
        switch kind {
        case .sinkBase:
            let sw = min(width - 100, 500.0), sd = min(depth - 120, 400.0)
            return (Vec2((width - sw) / 2, (depth - sd) / 2 - 20), Vec2(sw, sd))
        case .hobBase:
            let hw = min(width - 60, 780.0), hd = min(depth - 80, 500.0)
            return (Vec2((width - hw) / 2 + 10, (depth - hd) / 2), Vec2(hw - 20, hd - 20))
        default:
            return nil
        }
    }

    /// Bottom of the carcass above the floor.
    public var carcassBottom: Double { kind == .wall ? mountHeight : plinthHeight }
    public var topZ: Double { carcassBottom + height + (hasWorktop ? worktopThickness : 0) }
    /// Plan footprint including worktop overhang.
    public var footprint: Polygon2 {
        let o = hasWorktop ? worktopOverhang : 0
        return Polygon2.rectangle(origin: Vec2(0, -o), width: width, height: depth + o)
    }
}

public enum CabinetGenerator {
    /// A named panel in local coordinates, for both the mesh and the cut list.
    public struct Panel: Sendable, Equatable {
        public var name: String
        public var material: String
        public var origin: Vec3
        public var size: Vec3
        /// Sheet thickness direction: which axis holds the panel thickness.
        public var thickness: Double
        public var width: Double
        public var length: Double
        public var edgeBanding: String
    }

    public static func panels(_ spec: CabinetSpec) -> [Panel] {
        let t = spec.panelThickness
        let w = spec.width, d = spec.depth, h = spec.height
        let z0 = spec.baseZ + spec.carcassBottom
        var out: [Panel] = []
        func panel(_ name: String, _ material: String, origin: Vec3, size: Vec3, banding: String = "") {
            // Cut-list dimensions: thickness is the smallest axis, length the largest.
            let dims = [size.x, size.y, size.z].sorted()
            out.append(Panel(name: name, material: material, origin: origin, size: size, thickness: dims[0], width: dims[1], length: dims[2], edgeBanding: banding))
        }
        // Carcass: sides, bottom, top (wall/tall) or rails (base), back.
        if spec.kind == .filler {
            // A front-plane strip closing the gap at the end of a run; the plinth continues under it.
            panel("Passbit", spec.frontMaterial, origin: Vec3(0, -t, z0), size: Vec3(w, t, h), banding: "forkant")
            panel("Passbit vange", spec.carcassMaterial, origin: Vec3(w / 2 - t / 2, 0, z0), size: Vec3(t, 80, h))
            if spec.plinthHeight > 0 && spec.plinthHeight < 300 { panel("Sokkel", spec.carcassMaterial, origin: Vec3(0, 60, spec.baseZ), size: Vec3(w, t, spec.plinthHeight)) }
            return out
        }
        if spec.kind == .endPanel {
            // A finished side covering the carcass side and the plinth at a visible end.
            panel("Dekkside", spec.frontMaterial, origin: Vec3(0, -t, spec.baseZ), size: Vec3(w, d + t, spec.carcassBottom + h), banding: "4 sider")
            return out
        }
        if spec.kind.isUnderCounterMachine {
            // The machine stands on the floor in a 600 niche; only the worktop over it is
            // joinery (the machine itself is an appliance).
            if spec.hasWorktop {
                panel("Benkeplate", spec.worktopMaterial, origin: Vec3(0, -spec.worktopOverhang, z0 + h), size: Vec3(w, d + spec.worktopOverhang, spec.worktopThickness), banding: "forkant")
            }
            return out
        }
        panel("Side venstre", spec.carcassMaterial, origin: Vec3(0, 0, z0), size: Vec3(t, d, h), banding: "forkant")
        panel("Side høyre", spec.carcassMaterial, origin: Vec3(w - t, 0, z0), size: Vec3(t, d, h), banding: "forkant")
        panel("Bunn", spec.carcassMaterial, origin: Vec3(t, 0, z0), size: Vec3(w - 2 * t, d, t), banding: "forkant")
        if spec.kind.isBase {
            panel("Toppsvill fram", spec.carcassMaterial, origin: Vec3(t, 0, z0 + h - t), size: Vec3(w - 2 * t, 100, t))
            panel("Toppsvill bak", spec.carcassMaterial, origin: Vec3(t, d - 100 - spec.backThickness, z0 + h - t), size: Vec3(w - 2 * t, 100, t))
        } else {
            panel("Topp", spec.carcassMaterial, origin: Vec3(t, 0, z0 + h - t), size: Vec3(w - 2 * t, d, t), banding: "forkant")
        }
        panel("Bakplate", "HDF hvit \(Int(spec.backThickness)) mm", origin: Vec3(t, d - spec.backThickness, z0 + t), size: Vec3(w - 2 * t, spec.backThickness, h - 2 * t))
        // Wardrobe: a hat shelf 300 below the top (the rail hangs under it, see appliances).
        if spec.kind == .wardrobe {
            panel("Hylle", spec.carcassMaterial, origin: Vec3(t + 1, 20, z0 + h - t - 300), size: Vec3(w - 2 * t - 2, d - 20 - spec.backThickness, t), banding: "forkant")
        }
        // Shelves.
        if spec.shelves > 0 {
            let pitch = (h - 2 * t) / Double(spec.shelves + 1)
            for i in 1...spec.shelves {
                panel("Hylle", spec.carcassMaterial, origin: Vec3(t + 1, 20, z0 + t + pitch * Double(i) - t / 2), size: Vec3(w - 2 * t - 2, d - 20 - spec.backThickness, t), banding: "forkant")
            }
        }
        // Fronts: doors side by side, or drawer fronts stacked. Overlay with gaps.
        let g = spec.frontGap
        let frontDepth = -t
        if spec.kind.hasApplianceStack {
            // Drawer front below the appliances, a door above them; the appliances themselves
            // are not panels (see `appliances`).
            let drawerH = CabinetSpec.ovenBottom - 2 * g
            panel("Skuffefront", spec.frontMaterial, origin: Vec3(g, frontDepth, z0 + g), size: Vec3(w - 2 * g, t, drawerH), banding: "4 sider")
            let stack: Double
            switch spec.kind {
            case .ovenTower: stack = 2 * CabinetSpec.ovenHeight + g
            case .ovenMicrowaveTower: stack = CabinetSpec.ovenHeight + g + CabinetSpec.microwaveHeight
            default: stack = CabinetSpec.ovenHeight
            }
            let doorZ = z0 + CabinetSpec.ovenBottom + stack + g
            let doorH = z0 + h - g - doorZ
            if doorH > 50 { panel("Dør", spec.frontMaterial, origin: Vec3(g, frontDepth, doorZ), size: Vec3(w - 2 * g, t, doorH), banding: "4 sider") }
            panel("Sokkel", spec.carcassMaterial, origin: Vec3(0, 60, spec.baseZ), size: Vec3(w, t, spec.plinthHeight))
            return out
        }
        if spec.kind == .dishwasher {
            // Integrated dishwasher: no carcass, a full-height front hung on the machine's
            // door (opens down from the top), plinth below; the machine is an appliance.
            panel("Front oppvaskmaskin", spec.frontMaterial, origin: Vec3(g, frontDepth, z0 + g), size: Vec3(w - 2 * g, t, h - 2 * g), banding: "4 sider")
            panel("Sokkel", spec.carcassMaterial, origin: Vec3(0, 60, spec.baseZ), size: Vec3(w, t, spec.plinthHeight))
            return out
        }
        if spec.kind == .microwaveBase {
            // Microwave niche at the top of the carcass, one drawer front below it.
            let nicheH = CabinetSpec.microwaveHeight + 20
            panel("Skuffefront", spec.frontMaterial, origin: Vec3(g, frontDepth, z0 + g), size: Vec3(w - 2 * g, t, h - nicheH - 2 * g), banding: "4 sider")
            panel("Sokkel", spec.carcassMaterial, origin: Vec3(0, 60, spec.baseZ), size: Vec3(w, t, spec.plinthHeight))
            if spec.hasWorktop {
                panel("Benkeplate", spec.worktopMaterial, origin: Vec3(0, -spec.worktopOverhang, z0 + h), size: Vec3(w, d + spec.worktopOverhang, spec.worktopThickness), banding: "forkant")
            }
            return out
        }
        if spec.kind.isBlindCorner {
            // A blank front over the part that disappears into the corner, a door on the rest.
            let doorW = min(600, w - 580)
            let blindW = w - doorW
            let doorX = spec.kind == .blindCornerLeft ? blindW : 0
            let blindX = spec.kind == .blindCornerLeft ? 0 : doorW
            panel("Blindfront", spec.frontMaterial, origin: Vec3(blindX + g, frontDepth, z0 + g), size: Vec3(blindW - 2 * g, t, h - 2 * g), banding: "4 sider")
            panel("Dør", spec.frontMaterial, origin: Vec3(doorX + g, frontDepth, z0 + g), size: Vec3(doorW - 2 * g, t, h - 2 * g), banding: "4 sider")
            panel("Sokkel", spec.carcassMaterial, origin: Vec3(0, 60, spec.baseZ), size: Vec3(w, t, spec.plinthHeight))
            if spec.hasWorktop {
                panel("Benkeplate", spec.worktopMaterial, origin: Vec3(0, -spec.worktopOverhang, z0 + h), size: Vec3(w, d + spec.worktopOverhang, spec.worktopThickness), banding: "forkant")
            }
            return out
        }
        if spec.doors > 0 {
            let dw = (w - g * Double(spec.doors + 1)) / Double(spec.doors)
            for i in 0..<spec.doors {
                panel("Dør", spec.frontMaterial, origin: Vec3(g + Double(i) * (dw + g), frontDepth, z0 + g), size: Vec3(dw, t, h - 2 * g), banding: "4 sider")
            }
        }
        if spec.drawers > 0 {
            let dh = (h - g * Double(spec.drawers + 1)) / Double(spec.drawers)
            for i in 0..<spec.drawers {
                let z = z0 + g + Double(i) * (dh + g)
                panel("Skuffefront", spec.frontMaterial, origin: Vec3(g, frontDepth, z), size: Vec3(w - 2 * g, t, dh), banding: "4 sider")
                // Drawer box: two sides, back, bottom.
                let boxH = min(dh - 40, 180), boxD = d - 60, inner = w - 2 * t - 26
                panel("Skuffeside", "Skuffemateriale 16 mm", origin: Vec3(t + 13, 10, z + 20), size: Vec3(16, boxD, boxH))
                panel("Skuffeside", "Skuffemateriale 16 mm", origin: Vec3(w - t - 29, 10, z + 20), size: Vec3(16, boxD, boxH))
                panel("Skuffebakstykke", "Skuffemateriale 16 mm", origin: Vec3(t + 29, boxD - 6, z + 20), size: Vec3(inner - 32, 16, boxH))
                panel("Skuffebunn", "HDF hvit 6 mm", origin: Vec3(t + 29, 10, z + 20), size: Vec3(inner - 32, boxD - 16, 6))
            }
        }
        // Plinth.
        if spec.kind.isBase || spec.kind.isTall {
            panel("Sokkel", spec.carcassMaterial, origin: Vec3(0, 60, spec.baseZ), size: Vec3(w, t, spec.plinthHeight))
        }
        // Worktop.
        if spec.hasWorktop {
            panel("Benkeplate", spec.worktopMaterial, origin: Vec3(0, -spec.worktopOverhang, z0 + h), size: Vec3(w, d + spec.worktopOverhang, spec.worktopThickness), banding: "forkant")
        }
        return out
    }

    public static func mesh(_ spec: CabinetSpec) -> TriMesh {
        var mesh = TriMesh()
        for p in panels(spec) {
            let slot: UInt8 = p.name == "Dør" || p.name == "Skuffefront" || p.name == "Blindfront" || p.name == "Front oppvaskmaskin" || p.name == "Passbit" || p.name == "Dekkside" ? 1 : (p.name == "Benkeplate" ? 2 : (p.name == "Sokkel" ? 4 : 0))
            if p.name == "Benkeplate", let cut = spec.worktopCutout {
                // One worktop piece in the cut list, drawn with the sink or hob cut out.
                let o = p.origin
                let outer = [Vec2(o.x, o.y), Vec2(o.x + p.size.x, o.y), Vec2(o.x + p.size.x, o.y + p.size.y), Vec2(o.x, o.y + p.size.y)]
                let c0 = cut.origin, c1 = cut.origin + cut.size
                let hole = [Vec2(c0.x, c0.y), Vec2(c1.x, c0.y), Vec2(c1.x, c1.y), Vec2(c0.x, c1.y)]
                let poly = Polygon2(outer: outer, holes: [hole])
                var piece = TriMesh()
                piece.append(TriMesh.extrude(poly, on: Plane(origin: Vec3(0, 0, o.z), normal: .unitZ), height: p.size.z), slot: 2)
                mesh.appendPart(piece, name: p.name, length: p.length, width: p.width, thickness: p.thickness, material: p.material,
                                note: "utsparing \(Int(cut.size.x)) × \(Int(cut.size.y))")
            } else {
                // Each panel a part: its cut size and edge banding.
                var piece = TriMesh()
                piece.append(TriMesh.box(origin: p.origin, size: p.size), slot: slot)
                mesh.appendPart(piece, name: p.name, length: p.length, width: p.width, thickness: p.thickness, material: p.material,
                                note: p.edgeBanding.isEmpty ? "" : "kantlist \(p.edgeBanding)")
            }
        }
        for a in appliances(spec) { mesh.append(a.mesh, slot: a.slot) }
        for h in handles(spec) { mesh.append(TriMesh.box(origin: h.origin, size: h.size), slot: 5) }
        return mesh
    }

    /// A box with its faces turned inward and no top: a basin or a recess.
    static func openBox(origin o: Vec3, size s: Vec3) -> TriMesh {
        var m = TriMesh()
        let x0 = o.x, x1 = o.x + s.x, y0 = o.y, y1 = o.y + s.y, z0 = o.z, z1 = o.z + s.z
        func quad(_ a: Vec3, _ b: Vec3, _ c: Vec3, _ d: Vec3) {
            let n = (b - a).cross(d - a).normalized
            let plane = Plane(origin: a, normal: n)
            m.addFace(Polygon2(outer: [a, b, c, d].map { plane.to2D($0) }).normalized(), on: plane)
        }
        quad(Vec3(x0, y0, z0), Vec3(x1, y0, z0), Vec3(x1, y1, z0), Vec3(x0, y1, z0))          // bottom, faces up
        quad(Vec3(x0, y0, z0), Vec3(x0, y0, z1), Vec3(x1, y0, z1), Vec3(x1, y0, z0))          // front wall, faces +y
        quad(Vec3(x1, y1, z0), Vec3(x1, y1, z1), Vec3(x0, y1, z1), Vec3(x0, y1, z0))          // back wall, faces -y
        quad(Vec3(x0, y1, z0), Vec3(x0, y1, z1), Vec3(x0, y0, z1), Vec3(x0, y0, z0))          // left wall, faces +x
        quad(Vec3(x1, y0, z0), Vec3(x1, y0, z1), Vec3(x1, y1, z1), Vec3(x1, y1, z0))          // right wall, faces -x
        return m
    }

    /// Bar handles: horizontal at the top of drawer fronts, vertical on doors (at the side
    /// away from the hinge; both sides on a pair).
    public static func handles(_ spec: CabinetSpec) -> [(origin: Vec3, size: Vec3)] {
        var out: [(Vec3, Vec3)] = []
        let t = spec.panelThickness
        for p in panels(spec) {
            let front = p.origin.y - 12   // standing 12 mm off the front
            if p.name == "Skuffefront" || p.name == "Front oppvaskmaskin" {
                let len = min(200.0, p.size.x - 80)
                out.append((Vec3(p.origin.x + (p.size.x - len) / 2, front, p.origin.z + p.size.z - 50), Vec3(len, 12, 10)))
            } else if p.name == "Dør" {
                let len = min(200.0, p.size.z - 80)
                // Within reach: at the bottom of doors that start high (wall cabinets, the door
                // above the ovens), centred about 1050 above the floor on full-height doors,
                // near the top on low doors.
                let bottom = p.origin.z - spec.baseZ, top = bottom + p.size.z
                let zc: Double
                if bottom > 1200 {
                    zc = p.origin.z + 60
                } else if top > 1500 {
                    zc = spec.baseZ + min(max(1050 - len / 2, bottom + 60), top - 60 - len)
                } else {
                    zc = p.origin.z + max(60, min(p.size.z - 60 - len, p.size.z * 0.6))
                }
                // A pair: handles at the meeting edges in the middle. A single door (spanning the
                // middle): at the right edge (hinge left); a freezer opens the other way so a
                // fridge/freezer pair opens from the middle.
                let mid = p.origin.x + p.size.x / 2
                let single = p.origin.x < spec.width / 2 - t && p.origin.x + p.size.x > spec.width / 2 + t
                let atRight = spec.kind == .freezerTall ? false : (single ? true : mid < spec.width / 2)
                let x = atRight ? p.origin.x + p.size.x - 40 : p.origin.x + 30
                out.append((Vec3(x, front, zc), Vec3(10, 12, len)))
            }
        }
        return out
    }

    /// Built-in appliances (local coordinates) as meshes with their material slot:
    /// 3 appliance body (black glass), 5 steel parts (handles, controls, sink, tap, grilles),
    /// 6 glass.
    public static func appliances(_ spec: CabinetSpec) -> [(name: String, mesh: TriMesh, slot: UInt8)] {
        let t = spec.panelThickness, w = spec.width, d = spec.depth
        let z0 = spec.baseZ + spec.carcassBottom
        var out: [(String, TriMesh, UInt8)] = []
        func box(_ name: String, _ o: Vec3, _ s: Vec3, slot: UInt8) { out.append((name, TriMesh.box(origin: o, size: s), slot)) }

        /// Oven: black glass front with a window, a steel control strip and a bar handle.
        let g = spec.frontGap
        func oven(at z: Double) {
            let bw = w - 2 * t
            // Body inside the carcass, and a front plate as wide as the doors, flush with them.
            box("Innbyggingsovn", Vec3(t, 0, z), Vec3(bw, min(d, 560), CabinetSpec.ovenHeight), slot: 3)
            box("Ovn front", Vec3(g, -t, z), Vec3(w - 2 * g, t, CabinetSpec.ovenHeight), slot: 3)
            box("Ovn betjeningspanel", Vec3(g, -t - 2, z + CabinetSpec.ovenHeight - 70), Vec3(w - 2 * g, 2, 60), slot: 5)
            box("Ovn håndtak", Vec3(t + 40, -t - 34, z + CabinetSpec.ovenHeight - 110), Vec3(bw - 80, 16, 16), slot: 5)
            box("Ovn vindu", Vec3(t + 70, -t - 1, z + 90), Vec3(bw - 140, 1, 340), slot: 6)
        }
        /// Built-in microwave (594 × 382 × 317, black, left-hinged): black front with the
        /// window on the door, controls and a vertical handle on the right.
        func microwave(at z: Double) {
            let mw = min(w - 2 * t, 594.0), mh = CabinetSpec.microwaveHeight, md = min(d, 317.0)
            let x0 = (w - mw) / 2
            box("Innbyggingsmikro", Vec3(x0, 0, z), Vec3(mw, md, mh), slot: 3)
            box("Mikro front", Vec3(g, -t, z), Vec3(w - 2 * g, t, mh), slot: 3)
            box("Mikro betjeningspanel", Vec3(x0 + mw - 100, -t - 2, z + 16), Vec3(90, 2, mh - 32), slot: 5)
            box("Mikro håndtak", Vec3(x0 + mw - 130, -t - 30, z + 50), Vec3(14, 14, mh - 100), slot: 5)
            box("Mikro vindu", Vec3(x0 + 60, -t - 1, z + 60), Vec3(mw - 220, 1, mh - 120), slot: 6)
        }
        switch spec.kind {
        case .ovenTowerSingle:
            oven(at: z0 + CabinetSpec.ovenBottom)
        case .wardrobe:
            box("Klesstang", Vec3(t, d / 2 - 12, z0 + spec.height - t - 360), Vec3(w - 2 * t, 25, 25), slot: 5)
        case .microwaveBase:
            microwave(at: z0 + spec.height - CabinetSpec.microwaveHeight - 10)
        case .washer, .dryer:
            // Front loader, 597 × 600 × 850 on the floor: white enamel body, a control strip
            // with a dial at the top and a round door (chrome ring, glass), stood 10 behind
            // the worktop's front edge.
            let mw = min(w - 3, 597.0), mh = min(spec.carcassBottom + spec.height - 20, 850.0), md = min(d - 30, 600.0)
            let x0 = (w - mw) / 2, zb = spec.baseZ, fy = 10.0
            box(spec.kind == .washer ? "Vaskemaskin" : "Tørketrommel", Vec3(x0, fy, zb), Vec3(mw, md, mh), slot: 7)
            box("Betjeningspanel", Vec3(x0 + 10, fy - 2, zb + mh - 110), Vec3(mw - 20, 2, 95), slot: 3)
            box("Display", Vec3(x0 + mw * 0.45, fy - 3, zb + mh - 85), Vec3(120, 1, 40), slot: 6)
            // Round features on the front: a cylinder along −y (rotated from z).
            func disc(_ name: String, cx: Double, cz: Double, r: Double, from y0: Double, to y1: Double, slot: UInt8, n: Int = 40) {
                let c = Vec2(cx, cz)
                let ring = TriMesh.extrude(Polygon2(outer: (0..<n).map { k in let a = 2 * Double.pi * Double(k) / Double(n); return c + Vec2(cos(a), sin(a)) * r }).normalized(),
                                           on: Plane(origin: Vec3(0, 0, -y1), normal: .unitZ), height: y1 - y0)
                out.append((name, ring.transformed(by: .rotation(angle: .pi / 2, axis: .unitX)), slot))
            }
            disc("Programvelger", cx: x0 + mw - 90, cz: zb + mh - 62, r: 28, from: fy - 22, to: fy, slot: 5, n: 24)
            let dz = zb + mh * 0.47, dr = 210.0
            disc("Dørring", cx: x0 + mw / 2, cz: dz, r: dr, from: fy - 40, to: fy, slot: 5)
            disc("Dørglass", cx: x0 + mw / 2, cz: dz, r: dr - 45, from: fy - 46, to: fy - 40, slot: spec.kind == .washer ? 6 : 3)
            box("Dørhåndtak", Vec3(x0 + mw / 2 + dr - 30, fy - 60, dz - 50), Vec3(25, 20, 100), slot: 5)
            box("Sokkel maskin", Vec3(x0 + 20, fy + 30, zb), Vec3(mw - 40, 2, 20), slot: 3)
        case .dishwasher:
            box("Oppvaskmaskin", Vec3(t, 0, z0), Vec3(w - 2 * t, min(d, 550), spec.height - 10), slot: 3)
        case .ovenTower:
            oven(at: z0 + CabinetSpec.ovenBottom)
            oven(at: z0 + CabinetSpec.ovenBottom + CabinetSpec.ovenHeight + spec.frontGap)
        case .ovenMicrowaveTower:
            oven(at: z0 + CabinetSpec.ovenBottom)
            microwave(at: z0 + CabinetSpec.ovenBottom + CabinetSpec.ovenHeight + spec.frontGap)
        case .sinkBase:
            guard let cut = spec.worktopCutout else { break }
            let zTop = z0 + spec.height + spec.worktopThickness
            // Basin: an open steel box hanging in the cut-out, with a rim on the worktop.
            let basinDepth = 180.0
            out.append(("Kjøkkenvask", openBox(origin: Vec3(cut.origin.x + 2, cut.origin.y + 2, zTop - basinDepth), size: Vec3(cut.size.x - 4, cut.size.y - 4, basinDepth)), 5))
            let rim = 14.0
            for (o, sz) in [
                (Vec3(cut.origin.x - rim, cut.origin.y - rim, zTop), Vec3(cut.size.x + 2 * rim, rim, 2)),
                (Vec3(cut.origin.x - rim, cut.origin.y + cut.size.y, zTop), Vec3(cut.size.x + 2 * rim, rim, 2)),
                (Vec3(cut.origin.x - rim, cut.origin.y, zTop), Vec3(rim, cut.size.y, 2)),
                (Vec3(cut.origin.x + cut.size.x, cut.origin.y, zTop), Vec3(rim, cut.size.y, 2)),
            ] { box("Vaskekant", o, sz, slot: 5) }
            // Tap behind the basin: a column with a spout reaching over it.
            let tx = w / 2 - 16, ty = cut.origin.y + cut.size.y + 40
            box("Blandebatteri", Vec3(tx, ty, zTop), Vec3(32, 32, 240), slot: 5)
            box("Blandebatteri tut", Vec3(tx + 4, ty - 190, zTop + 210), Vec3(24, 220, 24), slot: 5)
        case .hobBase:
            guard let cut = spec.worktopCutout else { break }
            let zTop = z0 + spec.height + spec.worktopThickness
            // Glass top sitting in the cut-out, flush with the worktop.
            let gx = cut.origin.x - 10, gy = cut.origin.y - 10, gw = cut.size.x + 20, gd = cut.size.y + 20
            box("Platetopp induksjon", Vec3(gx, gy, zTop - 4), Vec3(gw, gd, 6), slot: 3)
            // Four zones as thin steel-coloured frames, two each side of the downdraft slot.
            let zone = min(190.0, (gw - 200) / 2 - 40)
            for (cx, cy) in [(gx + 60, gy + 40), (gx + 60, gy + gd - 40 - zone), (gx + gw - 60 - zone, gy + 40), (gx + gw - 60 - zone, gy + gd - 40 - zone)] {
                for (o, sz) in [
                    (Vec3(cx, cy, zTop + 2), Vec3(zone, 6, 1)), (Vec3(cx, cy + zone - 6, zTop + 2), Vec3(zone, 6, 1)),
                    (Vec3(cx, cy, zTop + 2), Vec3(6, zone, 1)), (Vec3(cx + zone - 6, cy, zTop + 2), Vec3(6, zone, 1)),
                ] { box("Kokesone", o, sz, slot: 5) }
            }
            // Integrated downdraft extractor in the middle: a recessed slot with a grille.
            let sx = gx + gw / 2 - 60, sw = 120.0, sy = gy + 40, sd = gd - 80
            out.append(("Avtrekk nedtrekk", openBox(origin: Vec3(sx, sy, zTop - 40), size: Vec3(sw, sd, 42)), 3))
            let bars = 9
            for i in 0..<bars {
                let y = sy + 8 + Double(i) * (sd - 16) / Double(bars - 1)
                box("Avtrekksrist", Vec3(sx + 6, y - 3, zTop - 2), Vec3(sw - 12, 6, 3), slot: 5)
            }
        default:
            break
        }
        return out.map { (name: $0.0, mesh: $0.1, slot: $0.2) }
    }

    public static func snapPoints(_ spec: CabinetSpec) -> [Vec3] {
        let z0 = spec.baseZ, z1 = spec.baseZ + spec.topZ
        var out: [Vec3] = []
        for x in [0.0, spec.width] { for y in [0.0, spec.depth] { out.append(Vec3(x, y, z0)); out.append(Vec3(x, y, z1)) } }
        return out
    }

    /// Hardware for the cut list.
    public static func hardware(_ spec: CabinetSpec) -> [(name: String, quantity: Double, unit: String)] {
        var out: [(String, Double, String)] = []
        if spec.kind == .filler || spec.kind == .endPanel { return [("Monteringsbeslag", 2, "stk")] }
        switch spec.kind {
        case .wardrobe: out.append(("Klesstang med braketter", 1, "sett"))
        case .dishwasher: out.append(("Integrert oppvaskmaskin 60 cm", 1, "stk"))
        case .washer: out.append(("Vaskemaskin frontmatet 60 cm, for innbygging under benk (uten topplate)", 1, "stk")); out.append(("Vannstopper med lekkasjesensor", 1, "stk")); out.append(("Dryppskål", 1, "stk"))
        case .dryer: out.append(("Tørketrommel varmepumpe 60 cm, for innbygging under benk (uten topplate)", 1, "stk"))
        case .fridgeTall: out.append(("Integrert kjøleskap 60 cm, nisjehøyde 1780", 1, "stk"))
        case .freezerTall: out.append(("Integrert fryseskap 60 cm, nisjehøyde 1780", 1, "stk"))
        case .ovenTowerSingle: out.append(("Innbyggingsovn 60 cm", 1, "stk"))
        case .microwaveBase: out.append(("Innbyggingsmikro 60 cm (Siemens BF523LMB1, 382 × 594 × 317)", 1, "stk"))
        case .ovenTower: out.append(("Innbyggingsovn 60 cm", 2, "stk"))
        case .ovenMicrowaveTower: out.append(("Innbyggingsovn 60 cm", 1, "stk")); out.append(("Innbyggingsmikro 60 cm", 1, "stk"))
        case .sinkBase: out.append(("Kjøkkenvask rustfri, underlimt", 1, "stk")); out.append(("Blandebatteri", 1, "stk"))
        case .hobBase: out.append(("Platetopp induksjon med integrert avtrekk 80 cm", 1, "stk")); out.append(("Avtrekkskanal / kullfilter", 1, "sett"))
        default: break
        }
        if spec.doors > 0 { out.append(("Hengsler 110° med demping", Double(spec.doors * (spec.height > 900 ? 3 : 2)), "stk")) }
        if spec.drawers > 0 { out.append(("Skuffeskinner fullt uttrekk (par)", Double(spec.drawers), "par")) }
        out.append(("Håndtak", Double(spec.doors + spec.drawers + (spec.kind == .dishwasher ? 1 : 0)), "stk"))
        if spec.shelves > 0 { out.append(("Hyllebærere", Double(spec.shelves * 4), "stk")) }
        if spec.kind.isUnderCounterMachine { out.append(("Benkeplatebeslag / vinkler", 2, "stk")); return out }
        out.append(("Konfirmatskruer / plugger", 24, "stk"))
        if spec.kind.isBase && spec.kind != .dishwasher { out.append(("Stillbare sokkelben", 4, "stk")) }
        if spec.kind == .wall { out.append(("Oppheng for overskap", 2, "stk")) }
        return out
    }
}
