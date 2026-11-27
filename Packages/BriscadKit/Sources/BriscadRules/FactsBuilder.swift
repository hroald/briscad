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
            ]
            subjects.append(RuleSubject(kind: .room, id: "room-\(room.id)", name: name, facts: facts))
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
            subjects.append(RuleSubject(kind: .opening, id: "opening-\(i)-\(spec.id.uuidString.prefix(4))", name: name, facts: facts))
        }

        for e in model.allEntities {
            guard let stair = e.content.stair else { continue }
            let sol = stair.solve()
            let out = StairGenerator.generate(stair)
            subjects.append(RuleSubject(kind: .stair, id: "stair-\(e.id)", name: e.name, facts: [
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
            ]))
        }

        subjects.append(RuleSubject(kind: .model, id: "model", name: "Boenhet", facts: [
            "room_count": .number(Double(rooms.count)),
            "storage_area": .number(storageArea),
            "net_floor_area": .number(rooms.reduce(0) { $0 + $1.areaSquareMetres }),
            "tilgjengelig_boenhet": .bool(settings.compliance.tilgjengeligBoenhet),
            "rooms": .list(roomNames.map { .string($0) }),
        ]))
        return Snapshot(rooms: rooms, subjects: subjects)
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
