import BriscadCore
import BriscadGeometry
import BriscadModel
import BriscadParametric
import Foundation

/// Elevations of cabinet runs: every run of cabinets facing the same way along the same back
/// line is drawn from the front with its fronts, worktop and appliances, a cabinet code on
/// each unit, a width chain underneath and heights at the side. One page per run.
public enum KitchenElevation {
    public struct Options: Sendable {
        public var projectName = "Briscad"
        public var pageWidth = DrawingPage.a3Landscape.width
        public var pageHeight = DrawingPage.a3Landscape.height
        public var margin = 15.0
        public var date = Date()
        public init() {}
    }

    /// Short code for a cabinet: kind letters and width in cm (B60, V80, OV60 …).
    public static func code(_ s: CabinetSpec) -> String {
        let cm = Int((s.width / 10).rounded())
        let prefix: String
        switch s.kind {
        case .base: prefix = "B"
        case .drawerBase: prefix = "BS"
        case .sinkBase: prefix = "BV"
        case .hobBase: prefix = "BP"
        case .microwaveBase: prefix = "BM"
        case .dishwasher: prefix = "OPM"
        case .washer: prefix = "VM"
        case .dryer: prefix = "TT"
        case .blindCornerLeft: prefix = "HJV"
        case .blindCornerRight: prefix = "HJH"
        case .wall: prefix = "O"
        case .tall: prefix = "H"
        case .fridgeTall: prefix = "HK"
        case .freezerTall: prefix = "HF"
        case .ovenTowerSingle: prefix = "HO"
        case .ovenTower: prefix = "HOO"
        case .ovenMicrowaveTower: prefix = "HOM"
        case .wardrobe: prefix = "G"
        case .filler: prefix = "PB"
        case .endPanel: prefix = "DS"
        }
        return "\(prefix)\(cm)"
    }

    /// A run: cabinets with their position along the run (mm from its left end, seen from the front).
    public struct Run: Sendable {
        public var name: String
        public var cabinets: [(name: String, spec: CabinetSpec, u: Double, floor: Double)]
        public var length: Double { cabinets.map { $0.u + $0.spec.width }.max() ?? 0 }
    }

    /// Groups the model's cabinets into runs.
    public static func runs(in model: Model) -> [Run] {
        struct Key: Hashable { var angle: Int; var back: Int; var floor: Int }
        var groups: [Key: [(String, CabinetSpec, Vec2, Vec2, Double)]] = [:]
        for e in model.allEntities {
            guard let c = e.content.cabinet else { continue }
            let t = model.worldTransform(of: e.id)
            let origin = t.apply(toPoint: Vec3(0, 0, 0))
            let xAxis = t.apply(toVector: Vec3(1, 0, 0))
            let dir = Vec2(xAxis.x, xAxis.y).normalized
            let backPoint = t.apply(toPoint: Vec3(0, c.depth, 0))
            let normal = dir.perpendicular                               // towards the back
            let back = Vec2(backPoint.x, backPoint.y).dot(normal)
            let floor = origin.z + c.baseZ
            let deg = Int((atan2(dir.y, dir.x) * 180 / .pi).rounded())
            let key = Key(angle: ((deg % 360) + 360) % 360, back: Int((back / 150).rounded()), floor: Int((floor / 100).rounded()))
            groups[key, default: []].append((e.name, c, Vec2(origin.x, origin.y), dir, floor))
        }
        var out: [Run] = []
        for (_, list) in groups.sorted(by: { ($0.key.floor, $0.key.angle, $0.key.back) < ($1.key.floor, $1.key.angle, $1.key.back) }) {
            guard let first = list.first else { continue }
            let dir = first.3
            let along = list.map { $0.2.dot(dir) }
            let start = along.min() ?? 0
            var cabinets = list.map { ($0.0, $0.1, $0.2.dot(dir) - start, $0.4) }
            cabinets.sort { $0.2 < $1.2 }
            let heading = Int((atan2(dir.y, dir.x) * 180 / .pi).rounded())
            let side: String
            switch ((heading % 360) + 360) % 360 {
            case 0: side = "sett fra sør"      // runs along +x, fronts face −y
            case 90: side = "sett fra øst"
            case 180: side = "sett fra nord"
            case 270: side = "sett fra vest"
            default: side = "\(heading)°"
            }
            out.append(Run(name: "Skaprekke \(out.count + 1) (\(side), kote \(Int(first.4)))", cabinets: cabinets))
        }
        return out
    }

    public static func pages(for model: Model, options o: Options = Options()) -> [DrawingPage] {
        runs(in: model).enumerated().map { page(for: $0.element, number: $0.offset + 1, options: o) }
    }

    public static func page(for run: Run, number: Int, options o: Options) -> DrawingPage {
        var items: [DrawingItem] = []
        let height = run.cabinets.map { $0.spec.kind == .wall ? $0.spec.mountHeight + $0.spec.height : $0.spec.carcassBottom + $0.spec.height + 40 }.max() ?? 2400
        let extentX = run.length + 2400, extentY = height + 1400
        let drawW = o.pageWidth - 2 * o.margin, drawH = o.pageHeight - 2 * o.margin - SheetDecor.titleBlockHeight
        let scale = [20.0, 25, 50, 100].first { extentX / $0 <= drawW && extentY / $0 <= drawH } ?? 100
        let originModel = Vec2(-1200, -900)
        let offset = Vec2(o.margin + (drawW - extentX / scale) / 2, o.margin + SheetDecor.titleBlockHeight + (drawH - extentY / scale) / 2)
        func P(_ u: Double, _ z: Double) -> Vec2 { offset + (Vec2(u, z) - originModel) / scale }
        func rect(_ u0: Double, _ z0: Double, _ u1: Double, _ z1: Double, fill: Double = 1, stroke: Double = 0.25) {
            items.append(.polygon(Polygon2(outer: [P(u0, z0), P(u1, z0), P(u1, z1), P(u0, z1)]), fill: fill, stroke: stroke))
        }
        // Floor.
        items.append(.line(P(-600, 0), P(run.length + 600, 0), width: 0.5, dashed: false))
        var heights = Set<Int>()
        for c in run.cabinets {
            let s = c.spec, u = c.u
            // Seen from the front, local +x runs left to right.
            let panels = CabinetGenerator.panels(s)
            let fronts = panels.filter { ["Dør", "Skuffefront", "Blindfront", "Front oppvaskmaskin", "Passbit", "Dekkside"].contains($0.name) }
            let zb = s.carcassBottom, zt = s.carcassBottom + s.height
            rect(u, zb, u + s.width, zt, fill: 0.92, stroke: 0.3)
            for p in panels where p.name == "Sokkel" { rect(u + p.origin.x, 0, u + p.origin.x + p.size.x, p.size.z, fill: 0.7, stroke: 0.2) }
            for p in fronts { rect(u + p.origin.x, p.origin.z - s.baseZ, u + p.origin.x + p.size.x, p.origin.z - s.baseZ + p.size.z, fill: 1, stroke: 0.25) }
            for a in CabinetGenerator.appliances(s) where a.slot == 3 || a.slot == 6 {
                let b = a.mesh.bounds
                rect(u + b.min.x, b.min.z - s.baseZ, u + b.max.x, b.max.z - s.baseZ, fill: a.slot == 6 ? 0.8 : 0.35, stroke: 0.2)
            }
            for h in CabinetGenerator.handles(s) {
                rect(u + h.origin.x, h.origin.z - s.baseZ, u + h.origin.x + h.size.x, h.origin.z - s.baseZ + h.size.z, fill: 0.2, stroke: 0.1)
            }
            // Worktop (separate slabs in built kitchens; drawn for every base unit).
            if s.kind.isBase || s.kind == .filler && s.plinthHeight < 300 {
                rect(u - (u == 0 ? 0 : 0), zt, u + s.width, zt + s.worktopThickness, fill: 0.55, stroke: 0.25)
                heights.insert(Int(zt + s.worktopThickness))
            }
            heights.insert(Int(zb)); heights.insert(Int(zt))
            // Code and width.
            // Code in the plinth band (or under a wall cabinet).
            let labelZ = s.kind == .wall ? zb - 120 : max(20, s.plinthHeight / 2 - 40)
            items.append(.text(code(s), at: P(u + s.width / 2, labelZ), size: 2.6, angle: 0, align: .center))
        }
        // Width chains: base level and wall cabinets.
        func chain(_ list: [(name: String, spec: CabinetSpec, u: Double, floor: Double)], z: Double) {
            guard !list.isEmpty else { return }
            var stops: [(Double, String)] = []
            for c in list { stops.append((c.u, "")); stops.append((c.u + c.spec.width, "")) }
            var seen = Set<Int>()
            stops = stops.filter { seen.insert(Int($0.0.rounded())).inserted }
            let lo = stops.map(\.0).min()!, hi = stops.map(\.0).max()!
            PlanDrawing.dimension(&items, from: Vec2(lo, z), to: Vec2(hi, z), offset: .zero, P: { P($0.x, $0.y) }, L: { $0 / scale },
                                  text: nil, stops: stops.map { ($0.0 - lo, $0.1) })
            if list.count > 1 { PlanDrawing.dimension(&items, from: Vec2(lo, z - 250), to: Vec2(hi, z - 250), offset: .zero, P: { P($0.x, $0.y) }, L: { $0 / scale },
                                  text: nil, stops: [(0, ""), (hi - lo, "")]) }
        }
        chain(run.cabinets.filter { $0.spec.kind != .wall }, z: -350)
        let walls = run.cabinets.filter { $0.spec.kind == .wall }
        chain(walls, z: (walls.map { $0.spec.mountHeight + $0.spec.height }.max() ?? 2300) + 350)
        // Heights at the left.
        let hs = heights.sorted()
        if hs.count > 1 {
            var stops = [(0.0, "")] + hs.map { (Double($0), "") }
            var seen = Set<Int>()
            stops = stops.filter { seen.insert(Int($0.0)).inserted }
            for i in 0..<(stops.count - 1) {
                let a = P(-500, stops[i].0), b = P(-500, stops[i + 1].0)
                items.append(.line(a, b, width: 0.18, dashed: false))
                items.append(.line(a + Vec2(-1.2, -1.2), a + Vec2(1.2, 1.2), width: 0.3, dashed: false))
                items.append(.text("\(Int(stops[i + 1].0 - stops[i].0))", at: Vec2(a.x - 1.5, (a.y + b.y) / 2), size: 2.2, angle: .pi / 2, align: .center))
            }
            if let last = stops.last { let t = P(-500, last.0); items.append(.line(t + Vec2(-1.2, -1.2), t + Vec2(1.2, 1.2), width: 0.3, dashed: false)) }
        }
        // Legend of the codes used.
        let used = Array(Set(run.cabinets.map { code($0.spec).filter(\.isLetter) })).sorted()
        let names: [String: String] = ["B": "benkeskap", "BS": "skuffeskap", "BV": "vaskeskap", "BP": "platetopp", "BM": "mikro", "OPM": "oppvaskmaskin",
                                       "HJV": "hjørne blind v.", "HJH": "hjørne blind h.", "O": "overskap", "H": "høyskap", "HK": "kjøleskap", "HF": "fryseskap",
                                       "HO": "ovn", "HOO": "to ovner", "HOM": "ovn og mikro", "G": "garderobe", "PB": "passbit", "DS": "dekkside"]
        let legend = used.map { "\($0) = \(names[$0] ?? $0)" }.joined(separator: "   ")
        items.append(.text(legend + "   (tall = bredde i cm)", at: Vec2(o.margin + 5, o.margin + SheetDecor.titleBlockHeight + 4), size: 2.2, angle: 0, align: .left))
        SheetDecor.frame(&items, width: o.pageWidth, height: o.pageHeight, margin: o.margin, project: o.projectName,
                         title: "Oppriss \(run.name)", scaleText: "Målestokk 1:\(Int(scale))", date: o.date, sheetNumber: "K\(number)")
        SheetDecor.scaleBar(&items, at: Vec2(o.pageWidth - o.margin - 120, o.margin + 12), scale: scale)
        return DrawingPage(width: o.pageWidth, height: o.pageHeight, title: "Oppriss \(run.name)", items: items)
    }
}
