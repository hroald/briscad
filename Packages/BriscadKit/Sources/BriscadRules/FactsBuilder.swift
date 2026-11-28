import BriscadCore
import BriscadGeometry
import BriscadModel
import BriscadParametric
import Foundation

/// Derives rule facts from a model: rooms (with their walls and openings), openings,
/// and the dwelling as a whole.
public enum FactsBuilder {
    public struct Snapshot: Sendable {
        public var rooms: [DetectedRoom]
        public var subjects: [RuleSubject]
    }

    public static func build(_ model: Model) -> Snapshot {
        let rooms = model.detectRooms()
        let walls = model.allEntities.filter { $0.content.wall != nil }
        let settings = model.settings
        var subjects: [RuleSubject] = []

        struct OpeningInfo {
            var wall: Entity
            var spec: WallSpec
            var opening: WallOpening
            var sideA: Vec2   // world, nudged off the left face
            var sideB: Vec2   // world, nudged off the right face
            var height: Double
            var z: Double
        }
        var openings: [OpeningInfo] = []
        for w in walls {
            let spec = w.content.wall!
            let t = model.worldTransform(of: w.id)
            for o in spec.openings where o.segment < spec.segmentCount {
                let (a, b) = spec.segment(o.segment)
                let dir = (b - a).normalized
                let n = dir.perpendicular
                let (oL, oR) = spec.faceOffsets
                let c = a + dir * (o.offset + o.width / 2)
                func world(_ p: Vec2) -> Vec2 { t.apply(toPoint: Vec3(p.x, p.y, spec.baseZ)).xy }
                openings.append(OpeningInfo(wall: w, spec: spec, opening: o,
                                            sideA: world(c + n * (oL + 20)), sideB: world(c + n * (oR - 20)), height: spec.height,
                                            z: t.apply(toPoint: Vec3(0, 0, spec.baseZ)).z))
            }
        }

        // Wall face segments in world space, generated once (not once per room).
        struct WallFaces { var z: Double; var height: Double; var midpoints: [Vec2] }
        let wallFaces: [WallFaces] = walls.map { w in
            let spec = w.content.wall!
            let t = model.worldTransform(of: w.id)
            let out = WallGenerator.generate(spec)
            return WallFaces(z: t.apply(toPoint: Vec3(0, 0, spec.baseZ)).z, height: spec.height,
                             midpoints: out.faceSegments.map { seg in
                                 let mid = (seg.0 + seg.1) * 0.5
                                 return t.apply(toPoint: Vec3(mid.x, mid.y, spec.baseZ)).xy
                             })
        }
        var ceilingSamplers: [UUID: (Vec2) -> Double] = [:]
        let hasRoofs = !model.roofs.isEmpty

        // Air valves (world position, role, airflow) for the airflow per room.
        struct Valve { var p: Vec3; var supply: Bool; var airflow: Double }
        let valves: [Valve] = model.allEntities.compactMap { e in
            guard let t = e.content.airTerminal else { return nil }
            return Valve(p: model.worldTransform(of: e.id).apply(toPoint: .zero), supply: t.role == .supply, airflow: t.airflow)
        }
        let designed = !valves.isEmpty
        var storageArea = 0.0
        var roomNames: [String] = []
        for room in rooms {
            let ann = settings.annotation(for: room.polygon, z: room.z)
            let usage = ann?.usage ?? .oppholdsrom
            let name = ann?.name ?? "Rom \(room.id + 1)"
            roomNames.append(name)
            let area = room.areaSquareMetres
            if usage == .bod { storageArea += area }

            // Walls bounding the room: a face segment midpoint lies on the room boundary.
            var heights: [Double] = []
            for w in wallFaces where abs(w.z - room.z) <= 50 {
                if w.midpoints.contains(where: { room.polygon.distanceToBoundary($0) <= 1 }) { heights.append(w.height) }
            }
            var height = heights.min() ?? 2400
            // Under a roof the ceiling slopes: report the height over the main part of the
            // room (the area at least 1.9 m high) and how much of the floor that is.
            var usableFraction = 1.0
            var maxHeight = height
            let level = settings.level(at: room.z) ?? Level(name: "", elevation: room.z)
            if hasRoofs {
                let ceiling: (Vec2) -> Double
                if let c = ceilingSamplers[level.id] { ceiling = c } else { ceiling = model.ceilingHeightSampler(level: level); ceilingSamplers[level.id] = ceiling }
                let (lo, hi) = room.polygon.bounds
                let step = 150.0
                var samples = 0, usable = 0
                var sumUsable = 0.0
                maxHeight = 0
                var y = lo.y + step / 2
                while y < hi.y {
                    var x = lo.x + step / 2
                    while x < hi.x {
                        let q = Vec2(x, y)
                        if room.polygon.contains(q) {
                            samples += 1
                            let h = ceiling(q)
                            maxHeight = max(maxHeight, h)
                            if h >= 1900 { usable += 1; sumUsable += h }
                        }
                        x += step
                    }
                    y += step
                }
                if samples > 0 {
                    usableFraction = Double(usable) / Double(samples)
                    height = usable > 0 ? sumUsable / Double(usable) : maxHeight
                }
            }

            let mine = openings.filter { abs($0.z - room.z) <= 50 && (room.polygon.contains($0.sideA) || room.polygon.contains($0.sideB)) }
            let windows = mine.filter { $0.opening.kind == .window }
            let doors = mine.filter { $0.opening.kind == .door }
            let glass = windows.reduce(0.0) { $0 + $1.opening.glassArea } / 1_000_000
            let escape = windows.contains { isEscapeWindow($0.opening) }
            let minDoorClear = doors.map { $0.opening.width - settings.compliance.doorFrameAllowance }.min()
            let facts: Facts = [
                "name": .string(name),
                "usage": .string(usage.rawValue),
                "varig_opphold": .bool(usage.isPermanentOccupancy),
                "area": .number(area),
                "perimeter": .number(room.perimeter / 1000),
                "height": .number(height / 1000),
                "max_height": .number(maxHeight / 1000),
                "usable_fraction": .number(usableFraction),
                "usable_area": .number(area * usableFraction),
                "volume": .number(area * height / 1000),
                "glass_area": .number(glass),
                "glass_ratio": .number(area > 0 ? glass / area : 0),
                "window_count": .number(Double(windows.count)),
                "door_count": .number(Double(doors.count)),
                "min_door_clear_width": .number(minDoorClear ?? 9999),
                "has_escape_window": .bool(escape),
                "turning_circle_fits": .bool(room.polygon.fitsCircle(diameter: 1500)),
                "beds": .number(Double(ann?.beds ?? 1)),
                "tilgjengelig_boenhet": .bool(settings.compliance.tilgjengeligBoenhet),
                "required_extract": .number(requiredExtract(usage)),
                "required_extract_forced": .number(usage == .kjokken ? 108 : requiredExtract(usage)),
                "has_ventilation": .bool(designed),
                "supply_airflow": .number(valves.filter { $0.supply && $0.p.z > room.z && $0.p.z < room.z + 3500 && room.polygon.contains($0.p.xy) }.reduce(0) { $0 + $1.airflow }),
                "extract_airflow": .number(valves.filter { !$0.supply && $0.p.z > room.z && $0.p.z < room.z + 3500 && room.polygon.contains($0.p.xy) }.reduce(0) { $0 + $1.airflow }),
            ]
            let centre = room.polygon.outer.reduce(Vec2.zero, +) / Double(max(1, room.polygon.outer.count))
            subjects.append(RuleSubject(kind: .room, id: "room-\(room.id)", name: name, facts: facts, anchor: Vec3(centre.x, centre.y, room.z + 1200), floorZ: room.z))
        }

        for (i, o) in openings.enumerated() {
            let spec = o.opening
            let inRooms = rooms.filter { abs($0.z - o.z) <= 50 && ($0.polygon.contains(o.sideA) || $0.polygon.contains(o.sideB)) }
            let isExterior = o.spec.isExterior || inRooms.count <= 1
            let name = "\(spec.kind.title) \(Int(spec.width))×\(Int(spec.height)) i \(o.wall.name)"
            let facts: Facts = [
                "kind": .string(spec.kind.rawValue),
                "width": .number(spec.width),
                "height": .number(spec.height),
                "sill": .number(spec.sill),
                "clear_width": .number(spec.width - settings.compliance.doorFrameAllowance),
                "is_exterior": .bool(isExterior),
                "is_entrance": .bool(spec.kind == .door && isExterior),
                "escape_ok": .bool(isEscapeWindow(spec)),
                "wall": .string(o.wall.name),
                "tilgjengelig_boenhet": .bool(settings.compliance.tilgjengeligBoenhet),
            ]
            let mid = (o.sideA + o.sideB) * 0.5
            subjects.append(RuleSubject(kind: .opening, id: "opening-\(i)-\(spec.id.uuidString.prefix(4))", name: name, facts: facts,
                                        anchor: Vec3(mid.x, mid.y, o.z + spec.sill + spec.height + 150), floorZ: o.z))
        }

        for e in model.allEntities {
            guard let stair = e.content.stair else { continue }
            let sol = stair.solve()
            let out = StairGenerator.generate(stair)
            let world = model.worldTransform(of: e.id)
            // Free height: from each tread up to the first thing overhead (slab edge, roof, beam).
            var headroom = 99_999.0
            for tread in out.treads {
                let c = tread.polygon.outer.reduce(Vec2.zero, +) / Double(max(1, tread.polygon.outer.count))
                let p = world.apply(toPoint: Vec3(c.x, c.y, tread.top + 5))
                let ray = Ray(origin: p, direction: Vec3(0, 0, 1))
                // Building parts only: furniture, imported models and wiring are not overhead
                // obstructions (and imported meshes are heavy to test).
                if let hit = model.pick(ray, where: { $0.id != e.id && $0.content.dimension == nil && $0.content.sketch == nil
                    && $0.content.furniture == nil && !$0.content.isMesh && $0.content.cable == nil && $0.content.electricalDevice == nil }) {
                    headroom = min(headroom, hit.t + 5)
                }
            }
            let first = out.treads.first.map { t -> Vec3 in
                let c = t.polygon.outer.reduce(Vec2.zero, +) / Double(max(1, t.polygon.outer.count))
                return world.apply(toPoint: Vec3(c.x, c.y, t.top + 1500))
            }
            subjects.append(RuleSubject(kind: .stair, id: "stair-\(e.id)", name: e.name, facts: [
                "headroom": .number(headroom),
                "headroom_required": .number(stair.headroomClearance),
                "has_balusters": .bool(stair.balusters),
                "baluster_gap": .number(stair.balusters ? stair.balusterGap : 0),
                "name": .string(e.name),
                "kind": .string(stair.kind.rawValue),
                "riser_height": .number(sol.riserHeight),
                "going": .number(sol.going),
                "formula": .number(sol.formula),
                "angle": .number(sol.angleDegrees),
                "width": .number(stair.width),
                "risers": .number(Double(sol.risers)),
                "total_rise": .number(stair.totalRise),
                "run": .number(out.run),
                "handrail_left": .bool(stair.handrailLeft),
                "handrail_right": .bool(stair.handrailRight),
                "handrail_height": .number(stair.handrailHeight),
                "tilgjengelig_boenhet": .bool(settings.compliance.tilgjengeligBoenhet),
            ], anchor: first, floorZ: world.apply(toPoint: Vec3(0, 0, stair.baseZ)).z))
        }

        subjects += railingSubjects(model)
        subjects += kitchenSubjects(model)

        subjects.append(RuleSubject(kind: .model, id: "model", name: "Boenhet", facts: [
            "room_count": .number(Double(rooms.count)),
            "storage_area": .number(storageArea),
            "net_floor_area": .number(rooms.reduce(0) { $0 + $1.areaSquareMetres }),
            "tilgjengelig_boenhet": .bool(settings.compliance.tilgjengeligBoenhet),
            "rooms": .list(roomNames.map { .string($0) }),
            "has_ventilation": .bool(designed),
            "total_supply": .number(valves.filter(\.supply).reduce(0) { $0 + $1.airflow }),
            "total_extract": .number(valves.filter { !$0.supply }.reduce(0) { $0 + $1.airflow }),
            "unit_heat_recovery": .number(model.allEntities.compactMap { $0.content.equipment?.heatRecovery }.first ?? 0),
            "unit_sfp": .number(model.allEntities.compactMap { $0.content.equipment?.sfp }.first ?? 99),
        ]))
        return Snapshot(rooms: rooms, subjects: subjects)
    }

    static func railingSubjects(_ model: Model) -> [RuleSubject] {
        model.allEntities.compactMap { e -> RuleSubject? in
            guard let r = e.content.railing, let p = r.path.first else { return nil }
            let anchor = model.worldTransform(of: e.id).apply(toPoint: Vec3(p.x, p.y, r.baseZ + r.height + 200))
            return RuleSubject(kind: .railing, id: "railing-\(e.id)", name: e.name, facts: [
                "name": .string(e.name),
                "location": .string(r.location.rawValue),
                "height": .number(r.height),
                "fall_height": .number(r.fallHeight),
                "largest_opening": .number(r.largestOpening),
                "climbable": .bool(r.isClimbable),
                "length": .number(r.length),
            ], anchor: anchor, floorZ: model.worldTransform(of: e.id).apply(toPoint: Vec3(0, 0, r.baseZ)).z)
        }
    }

    /// Cabinets (free space in front, worktop height, extractor clearance) and the kitchen
    /// on each level (working triangle between sink, hob and fridge).
    static func kitchenSubjects(_ model: Model) -> [RuleSubject] {
        struct Placed { var entity: Entity; var spec: CabinetSpec; var world: Transform
            func point(_ x: Double, _ y: Double, _ z: Double) -> Vec3 { world.apply(toPoint: Vec3(x, y, z)) }
            var centre: Vec3 { point(spec.width / 2, spec.depth / 2, spec.baseZ) }
        }
        let cabinets = model.allEntities.compactMap { e in e.content.cabinet.map { Placed(entity: e, spec: $0, world: model.worldTransform(of: e.id)) } }
        guard !cabinets.isEmpty else { return [] }
        let tilgjengelig = model.settings.compliance.tilgjengeligBoenhet
        var out: [RuleSubject] = []
        for c in cabinets {
            let s = c.spec
            guard s.kind != .wall else { continue }
            // Ray from the front, past the handles, at knee height.
            let z = s.baseZ + s.carcassBottom + min(400, s.height / 2)
            // Blind corners: measure in front of the door, not the part hidden by the next run.
            var fx = s.width / 2
            if s.kind.isBlindCorner {
                let doorW = min(600, s.width - 580)
                fx = s.kind == .blindCornerLeft ? s.width - doorW / 2 : doorW / 2
            }
            let origin = c.point(fx, -45, z)
            let dir = c.world.apply(toVector: Vec3(0, -1, 0))
            let len = (dir.x * dir.x + dir.y * dir.y + dir.z * dir.z).squareRoot()
            let ray = Ray(origin: origin, direction: dir / max(len, 1e-9))
            let hit = model.pick(ray, where: { $0.id != c.entity.id && ($0.content.wall != nil || $0.content.cabinet != nil || $0.content.stair != nil || $0.content.isBox) })
            let clearance = hit.map { $0.t + 45 } ?? 99_999
            // Wall cabinets above a hob.
            var above = 99_999.0
            if s.kind == .hobBase {
                let top = s.baseZ + s.carcassBottom + s.height + (s.hasWorktop ? s.worktopThickness : 30)
                let mid = c.point(s.width / 2, s.depth / 2, top)
                for w in cabinets where w.spec.kind == .wall {
                    let a = w.point(0, 0, w.spec.baseZ + w.spec.mountHeight), b = w.point(w.spec.width, w.spec.depth, w.spec.baseZ + w.spec.mountHeight)
                    if mid.x >= min(a.x, b.x) && mid.x <= max(a.x, b.x) && mid.y >= min(a.y, b.y) && mid.y <= max(a.y, b.y) {
                        above = min(above, a.z - top)
                    }
                }
            }
            let worktop = s.carcassBottom + s.height + (s.hasWorktop ? s.worktopThickness : 30)
            out.append(RuleSubject(kind: .cabinet, id: "cabinet-\(c.entity.id)", name: c.entity.name, facts: [
                "name": .string(c.entity.name),
                "kind": .string(s.kind.rawValue),
                "is_base": .bool(s.kind.isBase),
                "is_tall": .bool(s.kind.isTall && s.kind != .wardrobe),   // wardrobes are furniture, not kitchen
                "front_clearance": .number(clearance),
                "worktop_height": .number(worktop),
                "has_downdraft": .bool(s.kind == .hobBase),
                "clearance_above": .number(above),
                "tilgjengelig_boenhet": .bool(tilgjengelig),
            ], anchor: c.point(s.width / 2, -100, s.baseZ + s.carcassBottom + s.height + 300), floorZ: c.point(0, 0, s.baseZ).z))
        }
        // Working triangle per level.
        var levels: [Double: [Placed]] = [:]
        for c in cabinets { levels[(c.centre.z / 100).rounded() * 100, default: []].append(c) }
        for (z, list) in levels.sorted(by: { $0.key < $1.key }) {
            func centre(_ kinds: [CabinetSpec.Kind]) -> Vec3? { list.first { kinds.contains($0.spec.kind) }.map { $0.centre } }
            guard let sink = centre([.sinkBase]), let hob = centre([.hobBase]), let fridge = centre([.fridgeTall]) else { continue }
            func d(_ a: Vec3, _ b: Vec3) -> Double { ((a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y)).squareRoot() }
            let legs = [d(sink, hob), d(hob, fridge), d(fridge, sink)]
            out.append(RuleSubject(kind: .kitchen, id: "kitchen-\(Int(z))", name: "Arbeidstrekant vask–platetopp–kjøleskap", facts: [
                "name": .string("Arbeidstrekant vask–platetopp–kjøleskap"),
                "sink_hob": .number(legs[0]),
                "hob_fridge": .number(legs[1]),
                "fridge_sink": .number(legs[2]),
                "triangle": .number(legs.reduce(0, +)),
                "shortest_leg": .number(legs.min()!),
                "longest_leg": .number(legs.max()!),
            ], anchor: Vec3(hob.x, hob.y, z + 1500), floorZ: z))   // over the hob, not the centroid (it looked like it was about whatever sat there)
        }
        return out
    }

    /// TEK17 § 11-13 escape window (veiledning): ≥ 0.5 m wide, ≥ 0.6 m high, sum ≥ 1.5 m, sill ≤ 1.0 m.
    static func isEscapeWindow(_ o: WallOpening) -> Bool {
        o.kind == .window && o.width >= 500 && o.height >= 600 && o.width + o.height >= 1500 && o.sill <= 1000
    }

    /// TEK17 § 13-2 extract air per room type, m³/h (basic ventilation).
    static func requiredExtract(_ usage: RoomUsage) -> Double {
        switch usage {
        case .kjokken: 36
        case .bad: 54
        case .wc, .vaskerom: 36
        default: 0
        }
    }

    /// Convenience: build facts and evaluate the model's rule set.
    public static func evaluate(_ model: Model) -> (rooms: [DetectedRoom], results: [RuleResult]) {
        let snap = build(model)
        guard let set = try? RuleSet.bundled(model.settings.compliance.ruleSet) else { return (snap.rooms, []) }
        return (snap.rooms, RuleEngine.evaluate(set, subjects: snap.subjects))
    }
}
