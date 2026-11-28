import BriscadCore
import BriscadGeometry
import BriscadParametric
import Foundation

/// A kitchen look: materials for fronts, worktops, splash-backs and carcasses.
public struct KitchenStyle: Sendable, Equatable, Identifiable {
    public var id: String
    public var name: String
    public var fronts: String
    public var worktop: String
    public var splash: String
    public var carcass: String
    public var handles: String

    public init(id: String, name: String, fronts: String, worktop: String, splash: String, carcass: String = "melamine-white", handles: String = "steel") {
        self.id = id
        self.name = name
        self.fronts = fronts
        self.worktop = worktop
        self.splash = splash
        self.carcass = carcass
        self.handles = handles
    }

    public static let scandinavianOak = KitchenStyle(id: "scandinavian-oak", name: "Skandinavisk eik", fronts: "front-oak", worktop: "stone-light", splash: "tiles-white")
    public static let matteBlack = KitchenStyle(id: "matte-black", name: "Matt sort med eik", fronts: "front-black", worktop: "oak", splash: "plaster-grey", handles: "paint-anthracite")
    public static let classicWhite = KitchenStyle(id: "classic-white", name: "Klassisk hvit med marmor", fronts: "front-white", worktop: "marble", splash: "tiles-white")
    public static let sageGreen = KitchenStyle(id: "sage-green", name: "Salviegrønn med eik", fronts: "front-sage", worktop: "oak", splash: "tiles-white", handles: "paint-anthracite")
    public static let all: [KitchenStyle] = [.scandinavianOak, .matteBlack, .classicWhite, .sageGreen]
}

/// A row of cabinets along a line: fronts face to the right of `direction`.
public struct KitchenRun: Sendable {
    public var name: String
    /// Front-left corner of the first cabinet (on the front line).
    public var start: Vec2
    /// Unit direction along the run.
    public var direction: Vec2
    public var items: [(name: String, spec: CabinetSpec)]
    /// Wall cabinet widths placed from `wallFrom` along the run (empty for an island).
    public var wallCabinets: [Double]
    public var wallFrom: Double
    public var splashBack: Bool
    /// Extra worktop beyond the back of the cabinets (bar overhang on an island).
    public var backOverhang: Double
    /// Wall-to-wall length the run must fill; a filler closes what the cabinets leave.
    public var fillTo: Double?
    /// Cornice (taklist) along the top of the wall cabinets.
    public var cornice: Bool
    /// Finished end panels (dekksider) at both ends, full depth to the floor and under any
    /// bar overhang. Nil decides: islands (no splash-back, no wall cabinets) get them.
    public var endPanels: Bool?
    /// False for a run whose worktop another run carries (the back half of a double-sided
    /// island under one top).
    public var worktop: Bool = true
    var wantsEndPanels: Bool { endPanels ?? (!splashBack && wallCabinets.isEmpty) }

    public init(name: String, start: Vec2, direction: Vec2, items: [(name: String, spec: CabinetSpec)],
                wallCabinets: [Double] = [], wallFrom: Double = 0, splashBack: Bool = true, backOverhang: Double = 0,
                fillTo: Double? = nil, cornice: Bool = false, endPanels: Bool? = nil, worktop: Bool = true) {
        self.endPanels = endPanels
        self.worktop = worktop
        self.name = name
        self.start = start
        self.direction = direction.normalized
        self.items = items
        self.wallCabinets = wallCabinets
        self.wallFrom = wallFrom
        self.splashBack = splashBack
        self.backOverhang = backOverhang
        self.fillTo = fillTo
        self.cornice = cornice
    }

    public var facing: Vec2 { Vec2(direction.y, -direction.x) }
    public var length: Double { items.reduce(0) { $0 + $1.spec.width } }
}

/// Builds kitchens: cabinets along runs, one continuous worktop per stretch of base
/// cabinets (with sink and hob cut-outs), splash-backs, wall cabinets up to the ceiling,
/// all under one group with the style's materials painted on.
public enum KitchenBuilder {
    public static let worktopThickness = 30.0
    public static let worktopTop = 900.0          // plinth 150 + carcass 720 + worktop 30
    public static let wallCabinetBottom = 1400.0
    public static let wallCabinetHeight = 900.0

    @discardableResult
    public static func build(name: String, runs: [KitchenRun], style: KitchenStyle, z: Double,
                             into tx: inout TransactionBuilder, parent: EntityID? = nil) -> EntityID {
        let group = tx.insert(Entity(name: name, content: .group), parent: parent)
        for run in runs { buildRun(run, style: style, z: z, into: &tx, parent: group) }
        return group
    }

    private static func buildRun(_ run: KitchenRun, style: KitchenStyle, z: Double, into tx: inout TransactionBuilder, parent: EntityID) {
        var run = run
        // Auto filler: whatever the cabinets leave of the wall length goes into a filler at
        // the end of the run (or before a closing corner cabinet).
        if let target = run.fillTo {
            let gap = target - run.length
            if gap >= 3 {
                let filler = ("Passbit \(Int(gap.rounded()))", CabinetSpec(kind: .filler, width: gap))
                if let last = run.items.last, last.spec.kind == .blindCornerRight {
                    run.items.insert(filler, at: run.items.count - 1)
                } else {
                    run.items.append(filler)
                }
            }
        }
        // End panels: the finished sides of an island, carrying the bar overhang.
        if run.wantsEndPanels, !run.items.isEmpty {
            let depth = (run.items.map(\.spec.depth).max() ?? 580) + run.backOverhang
            let panel = CabinetSpec(kind: .endPanel, width: 19, depth: depth)
            run.items.insert(("Dekkside", panel), at: 0)
            run.items.append(("Dekkside", panel))
        }
        let runGroup = tx.insert(Entity(name: run.name, content: .group), parent: parent)
        let dir = run.direction, facing = run.facing, back = -facing
        let angle = atan2(dir.y, dir.x)
        func place(_ name: String, _ spec: CabinetSpec, at offset: Double, inset: Double, materials: [Int: String]) {
            let p = run.start + dir * offset + back * inset
            var e = Entity(name: name, transform: .translation(Vec3(p.x, p.y, z)) * .rotation(angle: angle, axis: .unitZ),
                           content: .parametric(.cabinet(spec)))
            e.materials = materials
            tx.insert(e, parent: runGroup)
        }
        let baseMaterials: [Int: String] = [0: style.carcass, 1: style.fronts, 2: style.worktop, 4: style.carcass, 5: style.handles]
        // Cabinets, remembering stretches of base cabinets for the worktop.
        var offset = 0.0
        var stretches: [(from: Double, to: Double, depth: Double, cutouts: [(Vec2, Vec2)])] = []
        var current: (from: Double, to: Double, depth: Double, cutouts: [(Vec2, Vec2)])? = nil
        for (name, specIn) in run.items {
            var spec = specIn
            spec.hasWorktop = false
            place(name, spec, at: offset, inset: 0, materials: baseMaterials)
            if spec.kind.isBase || spec.kind == .filler || spec.kind == .endPanel {
                if current == nil { current = (offset, offset, spec.kind == .endPanel ? 0 : spec.depth, []) }
                current!.to = offset + spec.width
                if spec.kind != .endPanel { current!.depth = max(current!.depth, spec.depth) }
                if let cut = spec.worktopCutout {
                    current!.cutouts.append((Vec2(offset + cut.origin.x, cut.origin.y), cut.size))
                }
            } else if let c = current {
                stretches.append(c)
                current = nil
            }
            offset += spec.width
        }
        if let c = current { stretches.append(c) }
        // Worktops: slabs with holes, 20 mm overhang at the front, more at the back if asked.
        for (i, st) in stretches.enumerated() where run.worktop {
            func pt(_ along: Double, _ depth: Double) -> Vec2 { run.start + dir * along + back * depth }
            let front = -20.0, rear = st.depth + run.backOverhang
            let outline = [pt(st.from, front), pt(st.to, front), pt(st.to, rear), pt(st.from, rear)]
            let holes = st.cutouts.map { (o, s) -> [Vec2] in
                [pt(o.x, o.y), pt(o.x + s.x, o.y), pt(o.x + s.x, o.y + s.y), pt(o.x, o.y + s.y)]
            }
            var slab = Entity(name: stretches.count > 1 ? "Benkeplate \(i + 1)" : "Benkeplate",
                              content: .parametric(.slab(SlabSpec(outline: outline, holes: holes, thickness: worktopThickness, topZ: z + worktopTop, construction: .worktop))))
            slab.materials = [0: style.worktop, 1: style.worktop, 2: style.worktop, 3: style.worktop]
            tx.insert(slab, parent: runGroup)
            // Splash-back behind the stretch, worktop to wall cabinets.
            if run.splashBack {
                let depth = st.depth
                let p = run.start + dir * st.from + back * (depth - 12)
                var splash = Entity(name: "Fliser bak benk", transform: .translation(Vec3(p.x, p.y, z + worktopTop)) * .rotation(angle: angle, axis: .unitZ),
                                    content: .box(size: Vec3(st.to - st.from, 12, wallCabinetBottom - worktopTop)))
                splash.materials = [0: style.splash]
                tx.insert(splash, parent: runGroup)
            }
        }
        // Tall cabinets at the open end of a wall run get a full-height end panel on that side.
        if !run.wantsEndPanels {
            if let first = run.items.first?.spec, first.kind.isTall {
                let p = CabinetSpec(kind: .endPanel, width: 19, depth: first.depth, height: first.height)
                place("Dekkside høyskap", p, at: -19, inset: 0, materials: baseMaterials)
            }
            if let last = run.items.last?.spec, last.kind.isTall {
                let p = CabinetSpec(kind: .endPanel, width: 19, depth: last.depth, height: last.height)
                place("Dekkside høyskap", p, at: offset, inset: 0, materials: baseMaterials)
            }
        }
        // Wall cabinets, backs on the same line as the base cabinets' backs.
        var wx = run.wallFrom
        let depthOfRun = run.items.map(\.spec.depth).max() ?? 580
        for w in run.wallCabinets {
            let spec = CabinetSpec(kind: .wall, width: w, height: wallCabinetHeight, mountHeight: wallCabinetBottom)
            place("Overskap \(Int(w))", spec, at: wx, inset: depthOfRun - spec.depth,
                  materials: [0: style.carcass, 1: style.fronts, 5: style.handles])
            wx += w
        }
        // Cornice along the front of the wall cabinets.
        if run.cornice && !run.wallCabinets.isEmpty {
            let total = run.wallCabinets.reduce(0, +)
            let p = run.start + dir * run.wallFrom + back * (depthOfRun - 320 - 18 - 20)
            var cornice = Entity(name: "Taklist", transform: .translation(Vec3(p.x, p.y, z + wallCabinetBottom + wallCabinetHeight)) * .rotation(angle: angle, axis: .unitZ),
                                 content: .box(size: Vec3(total, 20 + 18 + 320, 40)))
            cornice.materials = [0: style.fronts]
            tx.insert(cornice, parent: runGroup)
        }
    }
}

/// Ready-made kitchens to drop into a room; sizes in millimetres.
public enum KitchenPresets {
    public enum Layout: String, CaseIterable, Identifiable, Sendable {
        case uShapeIsland, lShapeIsland, galley, straightIsland
        public var id: String { rawValue }
        public var title: String {
            switch self {
            case .uShapeIsland: "U-kjøkken med øy"
            case .lShapeIsland: "L-kjøkken med øy"
            case .galley: "Parallellkjøkken"
            case .straightIsland: "Rett kjøkken med øy"
            }
        }
    }

    private static func base(_ w: Double) -> (String, CabinetSpec) { ("Benkeskap \(Int(w))", CabinetSpec(kind: .base, width: w)) }
    private static func drawers(_ w: Double) -> (String, CabinetSpec) { ("Skuffeskap \(Int(w))", CabinetSpec(kind: .drawerBase, width: w)) }
    private static func sink(_ w: Double) -> (String, CabinetSpec) { ("Oppvaskskap \(Int(w))", CabinetSpec(kind: .sinkBase, width: w)) }
    private static func hob(_ w: Double) -> (String, CabinetSpec) { ("Platetopp \(Int(w))", CabinetSpec(kind: .hobBase, width: w)) }
    private static func dishwasher() -> (String, CabinetSpec) { ("Oppvaskmaskin 600", CabinetSpec(kind: .dishwasher, width: 600)) }
    private static func fridge() -> (String, CabinetSpec) { ("Integrert kjøleskap 600", CabinetSpec(kind: .fridgeTall, width: 600)) }
    private static func freezer() -> (String, CabinetSpec) { ("Integrert fryseskap 600", CabinetSpec(kind: .freezerTall, width: 600)) }
    private static func pantry() -> (String, CabinetSpec) { ("Høyskap 600", CabinetSpec(kind: .tall, width: 600)) }
    private static func ovens() -> (String, CabinetSpec) { ("Høyskap to ovner 600", CabinetSpec(kind: .ovenTower, width: 600)) }
    private static func ovenMicro() -> (String, CabinetSpec) { ("Høyskap ovn og mikro 600", CabinetSpec(kind: .ovenMicrowaveTower, width: 600)) }
    private static func blindLeft() -> (String, CabinetSpec) { ("Hjørneskap 1180", CabinetSpec(kind: .blindCornerLeft, width: 1180)) }
    private static func blindRight() -> (String, CabinetSpec) { ("Hjørneskap 1180", CabinetSpec(kind: .blindCornerRight, width: 1180)) }

    /// Runs for a layout in a room whose inner south-west corner is `origin`, `width` along
    /// x and `depth` along y, cabinets against the north wall (and the side walls).
    public static func runs(_ layout: Layout, origin o: Vec2, width: Double, depth: Double) -> [KitchenRun] {
        let d = 580.0
        let north = Vec2(o.x, o.y + depth)            // inner north-west corner
        switch layout {
        case .uShapeIsland:
            // North wall between two blind corners; west wall with the fridge; east wall with
            // the oven towers; island in the middle.
            var northItems: [(String, CabinetSpec)] = [blindLeft(), drawers(600), sink(800), dishwasher(), drawers(800), drawers(600)]
            let used: Double = northItems.reduce(0) { $0 + $1.1.width } + 1180
            let rest: Double = width - used
            if rest >= 300 { northItems.append(base(rest)) }
            northItems.append(blindRight())
            let westItems: [(String, CabinetSpec)] = [freezer(), fridge(), drawers(800)]
            let eastItems: [(String, CabinetSpec)] = [base(570), pantry(), ovens(), ovenMicro()]
            let westLen = westItems.reduce(0) { $0 + $1.1.width }
            let eastLen = eastItems.reduce(0) { $0 + $1.1.width }
            var wallWidths: [Double] = []
            var left = width
            while left > 1000 { wallWidths.append(800); left -= 800 }
            wallWidths.append(left)
            let islandLen = min(3000.0, width - 2 * d - 2 * 1100)
            return [
                KitchenRun(name: "Nordvegg", start: Vec2(north.x, north.y - d), direction: Vec2(1, 0), items: northItems, wallCabinets: wallWidths, fillTo: width, cornice: true),
                KitchenRun(name: "Vestvegg", start: Vec2(north.x + d, north.y - d - westLen), direction: Vec2(0, 1), items: westItems,
                           wallCabinets: [700, 700 + d - 320], wallFrom: 600),
                KitchenRun(name: "Østvegg", start: Vec2(north.x + width - d, north.y - d), direction: Vec2(0, -1), items: eastItems,
                           wallCabinets: [570 + d - 320], wallFrom: -(d - 320)),
                KitchenRun(name: "Kjøkkenøy med platetopp", start: Vec2(north.x + (width - islandLen) / 2, north.y - d - 1200 - 1000), direction: Vec2(1, 0),
                           items: islandHobItems(islandLen), splashBack: false, backOverhang: 300),
            ]
        case .lShapeIsland:
            let westItems: [(String, CabinetSpec)] = [freezer(), fridge(), ovens()]
            let westLen = westItems.reduce(0) { $0 + $1.1.width }
            var northItems: [(String, CabinetSpec)] = [blindLeft(), drawers(800), sink(800), dishwasher(), hob(800)]
            let used = northItems.reduce(0) { $0 + $1.1.width }
            if width - used >= 300 { northItems.append(drawers(width - used)) }
            var wallWidths: [Double] = []
            var left = width
            while left > 1000 { wallWidths.append(800); left -= 800 }
            wallWidths.append(left)
            let islandLen = min(2800.0, width - d - 2 * 1100)
            return [
                KitchenRun(name: "Nordvegg", start: Vec2(north.x, north.y - d), direction: Vec2(1, 0), items: northItems, wallCabinets: wallWidths, fillTo: width, cornice: true),
                KitchenRun(name: "Vestvegg", start: Vec2(north.x + d, north.y - d - westLen), direction: Vec2(0, 1), items: westItems, wallCabinets: [600 + d - 320], wallFrom: 1200),
                KitchenRun(name: "Kjøkkenøy", start: Vec2(north.x + d + 1100, north.y - d - 1200 - 1000), direction: Vec2(1, 0),
                           items: islandItems(islandLen), splashBack: false, backOverhang: 300),
            ]
        case .galley:
            var northItems: [(String, CabinetSpec)] = [freezer(), fridge(), sink(800), dishwasher(), hob(800)]
            let used = northItems.reduce(0) { $0 + $1.1.width }
            if width - used >= 300 { northItems.append(drawers(width - used)) }
            var southItems: [(String, CabinetSpec)] = [ovens(), ovenMicro(), pantry(), drawers(800)]
            let usedS = southItems.reduce(0) { $0 + $1.1.width }
            if width - usedS >= 300 { southItems.append(base(width - usedS)) }
            var wallWidths: [Double] = []
            var left = width - 600
            while left > 1000 { wallWidths.append(800); left -= 800 }
            wallWidths.append(left)
            return [
                KitchenRun(name: "Nordvegg", start: Vec2(north.x, north.y - d), direction: Vec2(1, 0), items: northItems, wallCabinets: wallWidths, wallFrom: 600, fillTo: width, cornice: true),
                KitchenRun(name: "Sørvegg", start: Vec2(o.x + width, o.y + d), direction: Vec2(-1, 0), items: southItems, wallCabinets: [], splashBack: true, fillTo: width),
            ]
        case .straightIsland:
            var northItems: [(String, CabinetSpec)] = [freezer(), fridge(), ovenMicro(), sink(800), dishwasher(), drawers(800)]
            let used = northItems.reduce(0) { $0 + $1.1.width }
            if width - used >= 300 { northItems.append(base(width - used)) }
            var wallWidths: [Double] = []
            var left = width - 1200
            while left > 1000 { wallWidths.append(800); left -= 800 }
            wallWidths.append(left)
            let islandLen = min(3000.0, width - 2 * 900)
            return [
                KitchenRun(name: "Nordvegg", start: Vec2(north.x, north.y - d), direction: Vec2(1, 0), items: northItems, wallCabinets: wallWidths, wallFrom: 1200, fillTo: width, cornice: true),
                KitchenRun(name: "Kjøkkenøy med platetopp", start: Vec2(north.x + (width - islandLen) / 2, north.y - d - 1200 - 1000), direction: Vec2(1, 0),
                           items: islandHobItems(islandLen), splashBack: false, backOverhang: 300),
            ]
        }
    }

    private static func islandItems(_ length: Double) -> [(String, CabinetSpec)] {
        var out: [(String, CabinetSpec)] = []
        var left = length
        while left >= 600 {
            let w = min(800.0, left)
            out.append(("Øyskap \(Int(w))", CabinetSpec(kind: .drawerBase, width: w, depth: 900, drawers: 2)))
            left -= w
        }
        return out
    }

    private static func islandHobItems(_ length: Double) -> [(String, CabinetSpec)] {
        var out = islandItems(length)
        if out.count >= 2 {
            let w = out[out.count / 2].1.width
            out[out.count / 2] = ("Platetopp i øy \(Int(w))", CabinetSpec(kind: .hobBase, width: w, depth: 900, drawers: 2))
        }
        return out
    }
}
