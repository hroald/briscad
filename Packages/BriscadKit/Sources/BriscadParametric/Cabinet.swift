import BriscadCore
import BriscadGeometry
import Foundation

/// A kitchen or wardrobe cabinet built from sheet panels: carcass, back, shelves,
/// fronts, plinth and (for base cabinets) a worktop piece. Local origin is the front-left
/// corner at floor level; the cabinet extends along +x (width) and +y (depth, towards the wall).
public struct CabinetSpec: Codable, Sendable, Equatable, Hashable {
    public enum Kind: String, Codable, Sendable, CaseIterable, Identifiable {
        case base, drawerBase, sinkBase, wall, tall, ovenTower
        public var id: String { rawValue }
        public var title: String {
            switch self {
            case .base: "Benkeskap"
            case .drawerBase: "Skuffeskap"
            case .sinkBase: "Oppvaskskap"
            case .wall: "Overskap"
            case .tall: "Høyskap"
            case .ovenTower: "Høyskap med to ovner"
            }
        }
        public var isTall: Bool { self == .tall || self == .ovenTower }
        public var isBase: Bool { self == .base || self == .drawerBase || self == .sinkBase }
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
        self.width = width
        self.depth = depth ?? (kind == .wall ? 320 : 580)
        self.height = height ?? (kind == .wall ? 720 : (kind.isTall ? 2100 : 720))
        self.plinthHeight = kind == .wall ? 0 : plinthHeight
        self.mountHeight = mountHeight
        self.panelThickness = panelThickness
        self.backThickness = backThickness
        self.doors = doors ?? (kind == .drawerBase ? 0 : (kind == .ovenTower ? 1 : (width > 600 ? 2 : 1)))
        self.drawers = drawers ?? (kind == .drawerBase ? 3 : (kind == .ovenTower ? 1 : 0))
        self.shelves = shelves ?? (kind == .drawerBase || kind == .sinkBase || kind == .ovenTower ? 0 : (kind == .tall ? 4 : 1))
        self.frontGap = frontGap
        self.worktopThickness = worktopThickness
        self.worktopOverhang = worktopOverhang
        self.hasWorktop = hasWorktop ?? kind.isBase
        self.carcassMaterial = carcassMaterial
        self.frontMaterial = frontMaterial
        self.worktopMaterial = worktopMaterial
        self.baseZ = baseZ
    }

    /// Oven tower layout: the lower oven's bottom above the carcass bottom, and oven height.
    public static let ovenBottom = 600.0
    public static let ovenHeight = 595.0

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
        if spec.kind == .ovenTower {
            // Drawer front below the ovens, a door above the upper oven; the ovens themselves
            // are appliances (see `appliances`), not panels.
            let drawerH = CabinetSpec.ovenBottom - 2 * g
            panel("Skuffefront", spec.frontMaterial, origin: Vec3(g, frontDepth, z0 + g), size: Vec3(w - 2 * g, t, drawerH), banding: "4 sider")
            let doorZ = z0 + CabinetSpec.ovenBottom + 2 * CabinetSpec.ovenHeight + 2 * g
            let doorH = z0 + h - g - doorZ
            if doorH > 50 { panel("Dør", spec.frontMaterial, origin: Vec3(g, frontDepth, doorZ), size: Vec3(w - 2 * g, t, doorH), banding: "4 sider") }
            if spec.kind.isTall { panel("Sokkel", spec.carcassMaterial, origin: Vec3(0, 60, spec.baseZ), size: Vec3(w, t, spec.plinthHeight)) }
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
            let slot: UInt8 = p.name == "Dør" || p.name == "Skuffefront" ? 1 : (p.name == "Benkeplate" ? 2 : (p.name == "Sokkel" ? 4 : 0))
            mesh.append(TriMesh.box(origin: p.origin, size: p.size), slot: slot)
        }
        for a in appliances(spec) { mesh.append(TriMesh.box(origin: a.origin, size: a.size), slot: 3) }
        for h in handles(spec) { mesh.append(TriMesh.box(origin: h.origin, size: h.size), slot: 5) }
        return mesh
    }

    /// Bar handles: horizontal at the top of drawer fronts, vertical on doors (at the side
    /// away from the hinge; both sides on a pair).
    public static func handles(_ spec: CabinetSpec) -> [(origin: Vec3, size: Vec3)] {
        var out: [(Vec3, Vec3)] = []
        let t = spec.panelThickness
        for p in panels(spec) {
            let front = p.origin.y - 12   // standing 12 mm off the front
            if p.name == "Skuffefront" {
                let len = min(200.0, p.size.x - 80)
                out.append((Vec3(p.origin.x + (p.size.x - len) / 2, front, p.origin.z + p.size.z - 50), Vec3(len, 12, 10)))
            } else if p.name == "Dør" {
                let len = min(200.0, p.size.z - 80)
                let zc = p.origin.z + (spec.kind == .wall ? 60 : max(60, min(p.size.z - 60 - len, p.size.z * 0.6)))
                // A single door on a tall/base cabinet: handle at the right edge (hinge left).
                let atRight = p.origin.x + p.size.x > spec.width / 2 + t
                let x = atRight ? p.origin.x + p.size.x - 40 : p.origin.x + 30
                out.append((Vec3(x, front, zc), Vec3(10, 12, len)))
            }
        }
        return out
    }

    /// Built-in appliances as boxes (local coordinates): two ovens in an oven tower.
    public static func appliances(_ spec: CabinetSpec) -> [(name: String, origin: Vec3, size: Vec3)] {
        guard spec.kind == .ovenTower else { return [] }
        let t = spec.panelThickness, z0 = spec.baseZ + spec.carcassBottom
        var out: [(String, Vec3, Vec3)] = []
        for i in 0..<2 {
            let z = z0 + CabinetSpec.ovenBottom + Double(i) * (CabinetSpec.ovenHeight + spec.frontGap)
            out.append(("Innbyggingsovn", Vec3(t, -t, z), Vec3(spec.width - 2 * t, min(spec.depth, 560), CabinetSpec.ovenHeight)))
        }
        return out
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
        if spec.kind == .ovenTower { out.append(("Innbyggingsovn 60 cm", 2, "stk")) }
        if spec.doors > 0 { out.append(("Hengsler 110° med demping", Double(spec.doors * (spec.height > 900 ? 3 : 2)), "stk")) }
        if spec.drawers > 0 { out.append(("Skuffeskinner fullt uttrekk (par)", Double(spec.drawers), "par")) }
        out.append(("Håndtak", Double(spec.doors + spec.drawers), "stk"))
        if spec.shelves > 0 { out.append(("Hyllebærere", Double(spec.shelves * 4), "stk")) }
        out.append(("Konfirmatskruer / plugger", 24, "stk"))
        if spec.kind.isBase { out.append(("Stillbare sokkelben", 4, "stk")) }
        if spec.kind == .wall { out.append(("Oppheng for overskap", 2, "stk")) }
        return out
    }
}
