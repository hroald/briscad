import BriscadCore
import Foundation
import BriscadGeometry
import BriscadParametric

/// What a room is used for. Drives TEK17 rules (daylight, escape, ventilation, UU).
public enum RoomUsage: String, Codable, Sendable, CaseIterable, Identifiable {
    case oppholdsrom, soverom, kjokken, bad, wc, vaskerom, bod, gang, kontor, annet, trappebod
    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .oppholdsrom: "Oppholdsrom"
        case .soverom: "Soverom"
        case .kjokken: "Kjøkken"
        case .bad: "Bad"
        case .wc: "WC"
        case .vaskerom: "Vaskerom"
        case .bod: "Bod"
        case .gang: "Gang"
        case .kontor: "Kontor"
        case .annet: "Annet"
        case .trappebod: "Bod under trapp"
        }
    }

    /// "Rom for varig opphold" in TEK17 terms.
    public var isPermanentOccupancy: Bool {
        switch self { case .oppholdsrom, .soverom, .kjokken, .kontor: true; default: false }
    }
}

/// User data attached to a detected room, matched by the anchor point lying inside it.
public struct RoomAnnotation: Sendable, Equatable, Codable, Identifiable {
    public var id: UUID
    public var anchor: Vec2
    /// Level elevation the anchor belongs to.
    public var z: Double
    public var name: String
    public var usage: RoomUsage
    /// Number of beds for ventilation rules (soverom).
    public var beds: Int

    public init(id: UUID = UUID(), anchor: Vec2, z: Double = 0, name: String, usage: RoomUsage = .oppholdsrom, beds: Int = 1) {
        self.id = id
        self.anchor = anchor
        self.z = z
        self.name = name
        self.usage = usage
        self.beds = beds
    }

    private enum CodingKeys: String, CodingKey { case id, anchor, z, name, usage, beds }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        anchor = try c.decode(Vec2.self, forKey: .anchor)
        z = try c.decodeIfPresent(Double.self, forKey: .z) ?? 0
        name = try c.decode(String.self, forKey: .name)
        usage = try c.decodeIfPresent(RoomUsage.self, forKey: .usage) ?? .oppholdsrom
        beds = try c.decodeIfPresent(Int.self, forKey: .beds) ?? 1
    }
}

/// A storey. Walls drawn on a level start at its elevation; rooms are detected per level.
public struct Level: Sendable, Equatable, Codable, Identifiable {
    public var id: UUID
    public var name: String
    /// Finished floor elevation, mm.
    public var elevation: Double
    /// Floor-to-floor height, mm.
    public var height: Double

    public init(id: UUID = UUID(), name: String, elevation: Double, height: Double = 2800) {
        self.id = id
        self.name = name
        self.elevation = elevation
        self.height = height
    }

    public var top: Double { elevation + height }
    public func contains(z: Double) -> Bool { z >= elevation - 1 && z < top - 1 }
}

/// A saved view: camera, active level and interior cut.
public struct SavedScene: Sendable, Equatable, Codable, Identifiable {
    public var id: UUID
    public var name: String
    public var target: Vec3
    public var distance: Double
    public var yaw: Double
    public var pitch: Double
    public var isPerspective: Bool
    public var levelID: UUID?
    public var interior: Bool
    /// The section plane in the view (a point on it and the normal towards the cut-away
    /// side), if any.
    public var sectionPoint: Vec3? = nil
    public var sectionNormal: Vec3? = nil

    public init(id: UUID = UUID(), name: String, target: Vec3, distance: Double, yaw: Double, pitch: Double, isPerspective: Bool, levelID: UUID?, interior: Bool,
                sectionPoint: Vec3? = nil, sectionNormal: Vec3? = nil) {
        self.sectionPoint = sectionPoint
        self.sectionNormal = sectionNormal
        self.id = id
        self.name = name
        self.target = target
        self.distance = distance
        self.yaw = yaw
        self.pitch = pitch
        self.isPerspective = isPerspective
        self.levelID = levelID
        self.interior = interior
    }
}

public struct ComplianceSettings: Sendable, Equatable, Codable {
    /// Whether the dwelling must satisfy "tilgjengelig boenhet" (TEK17 § 12-2).
    public var tilgjengeligBoenhet: Bool = false
    /// Wall opening width minus this gives the door's free width (fri bredde), mm.
    public var doorFrameAllowance: Double = 100
    public var ruleSet: String = "tek17"
    public init() {}
}

/// A tag (layer, SketchUp's "tag"): entities carry at most one, hidden tags are not drawn.
public struct Tag: Sendable, Equatable, Codable, Identifiable, Hashable {
    public var id: UUID
    public var name: String
    public var visible: Bool
    public init(id: UUID = UUID(), name: String, visible: Bool = true) {
        self.id = id
        self.name = name
        self.visible = visible
    }
}

/// Unit price for a material or item name (matched as a case-insensitive substring).
public struct PriceEntry: Sendable, Equatable, Codable, Identifiable, Hashable {
    public var id: UUID
    public var match: String
    /// Price in NOK per unit: per metre for linear parts, per m² for sheets, per item otherwise.
    public var price: Double
    public init(id: UUID = UUID(), match: String, price: Double) {
        self.id = id
        self.match = match
        self.price = price
    }
}

public struct ModelSettings: Sendable, Equatable, Codable {
    public var displayUnit: LengthUnit = .millimetres
    public var rooms: [RoomAnnotation] = []
    public var compliance = ComplianceSettings()
    public var levels: [Level] = [Level(name: "1. etasje", elevation: 0)]
    public var scenes: [SavedScene] = []
    /// Direction of north, radians anticlockwise from the model's +y axis.
    public var northAngle: Double = 0
    public var tags: [Tag] = []
    public var prices: [PriceEntry] = PriceEntry.defaults
    /// Construction guide lines (from the tape measure and protractor): infinite lines that
    /// tools snap to.
    public var guides: [Guide] = []
    /// Materials made in this document (image textures), on top of the built-in library.
    public var customMaterials: [Material] = []

    public init() {}

    /// A material by id: the document's own first, then the built-in library.
    public func material(_ id: String?) -> Material? {
        guard let id else { return nil }
        return customMaterials.first { $0.id == id } ?? MaterialLibrary.material(id)
    }

    public var allMaterials: [Material] { MaterialLibrary.builtIn + customMaterials }

    public func tag(_ id: UUID?) -> Tag? { id.flatMap { i in tags.first { $0.id == i } } }

    private enum CodingKeys: String, CodingKey { case displayUnit, rooms, compliance, levels, scenes, northAngle, tags, prices, customMaterials, guides }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        displayUnit = try c.decodeIfPresent(LengthUnit.self, forKey: .displayUnit) ?? .millimetres
        rooms = try c.decodeIfPresent([RoomAnnotation].self, forKey: .rooms) ?? []
        compliance = try c.decodeIfPresent(ComplianceSettings.self, forKey: .compliance) ?? ComplianceSettings()
        levels = try c.decodeIfPresent([Level].self, forKey: .levels) ?? [Level(name: "1. etasje", elevation: 0)]
        scenes = try c.decodeIfPresent([SavedScene].self, forKey: .scenes) ?? []
        northAngle = try c.decodeIfPresent(Double.self, forKey: .northAngle) ?? 0
        tags = try c.decodeIfPresent([Tag].self, forKey: .tags) ?? []
        prices = try c.decodeIfPresent([PriceEntry].self, forKey: .prices) ?? PriceEntry.defaults
        customMaterials = try c.decodeIfPresent([Material].self, forKey: .customMaterials) ?? []
        guides = try c.decodeIfPresent([Guide].self, forKey: .guides) ?? []
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(displayUnit, forKey: .displayUnit)
        if !rooms.isEmpty { try c.encode(rooms, forKey: .rooms) }
        try c.encode(compliance, forKey: .compliance)
        try c.encode(levels, forKey: .levels)
        if !scenes.isEmpty { try c.encode(scenes, forKey: .scenes) }
        if northAngle != 0 { try c.encode(northAngle, forKey: .northAngle) }
        if !tags.isEmpty { try c.encode(tags, forKey: .tags) }
        if prices != PriceEntry.defaults { try c.encode(prices, forKey: .prices) }
        if !customMaterials.isEmpty { try c.encode(customMaterials, forKey: .customMaterials) }
        if !guides.isEmpty { try c.encode(guides, forKey: .guides) }
    }

    public var sortedLevels: [Level] { levels.sorted { $0.elevation < $1.elevation } }

    public func level(id: UUID) -> Level? { levels.first { $0.id == id } }

    /// The level whose range contains `z`, else the nearest below.
    public func level(at z: Double) -> Level? {
        let sorted = sortedLevels
        return sorted.last { z >= $0.elevation - 1 } ?? sorted.first
    }

    /// Adds a level stacked on top of the highest one.
    public mutating func addLevel() -> Level {
        let top = sortedLevels.last
        let level = Level(name: "\(levels.count + 1). etasje", elevation: top?.top ?? 0, height: top?.height ?? 2800)
        levels.append(level)
        return level
    }

    /// Annotation for a room polygon on a level, if one of the anchors lies inside it.
    public func annotation(for polygon: Polygon2, z: Double) -> RoomAnnotation? {
        rooms.first { abs($0.z - z) < 1 && polygon.contains($0.anchor) }
    }
}

/// The complete document state as a value. Cheap to snapshot, trivial to diff.
public struct Model: Sendable, Equatable, Codable {
    public private(set) var rootID: EntityID
    public private(set) var entities: [EntityID: Entity]
    public var settings: ModelSettings
    /// Binary assets (underlay images) by file name; stored next to model.json.
    public var assets: [String: Data] = [:]

    public init() {
        let root = Entity(name: "Model", content: .group)
        rootID = root.id
        entities = [root.id: root]
        settings = ModelSettings()
    }

    public var root: Entity { entities[rootID]! }

    // Entities are stored as an array on disk (a UUID-keyed dictionary would be encoded
    // as a flat key/value array by JSONEncoder, which is unreadable and fragile).
    private enum CodingKeys: String, CodingKey { case rootID, entities, settings }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        rootID = try c.decode(EntityID.self, forKey: .rootID)
        let list = try c.decode([Entity].self, forKey: .entities)
        entities = Dictionary(uniqueKeysWithValues: list.map { ($0.id, $0) })
        settings = try c.decodeIfPresent(ModelSettings.self, forKey: .settings) ?? ModelSettings()
        guard entities[rootID] != nil else {
            throw DecodingError.dataCorruptedError(forKey: .rootID, in: c, debugDescription: "root entity missing")
        }
    }

    public func encode(to encoder: Encoder) throws {
        // Assets are written as separate files by ModelFile.
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(rootID, forKey: .rootID)
        // Deterministic order: root first, then depth-first.
        try c.encode([root] + allEntities, forKey: .entities)
        try c.encode(settings, forKey: .settings)
    }

    public subscript(id: EntityID) -> Entity? { entities[id] }

    public func children(of id: EntityID) -> [Entity] {
        entities[id]?.children.compactMap { entities[$0] } ?? []
    }

    /// Depth-first, parents before children, excluding the root.
    public var allEntities: [Entity] {
        var out: [Entity] = []
        func visit(_ id: EntityID) {
            for c in children(of: id) {
                out.append(c)
                visit(c.id)
            }
        }
        visit(rootID)
        return out
    }

    public func worldTransform(of id: EntityID) -> Transform {
        var t = Transform.identity
        var cur = entities[id]
        while let e = cur, e.id != rootID {
            t = e.transform * t
            cur = e.parent.flatMap { entities[$0] }
        }
        return t
    }

    public func worldBounds(of id: EntityID) -> BBox {
        guard let e = entities[id] else { return .empty }
        var b = BBox.empty
        if let m = e.localMesh() {
            b.expand(m.bounds.transformed(by: worldTransform(of: id)))
        }
        for c in e.children { b.expand(worldBounds(of: c)) }
        return b
    }

    public var bounds: BBox {
        var b = worldBounds(of: rootID)
        if let m = root.localMesh() { b.expand(m.bounds) }
        return b
    }

    /// All walls with their world transforms.
    public var walls: [(spec: WallSpec, transform: Transform)] {
        allEntities.compactMap { e in e.content.wall.map { (spec: $0, transform: worldTransform(of: e.id)) } }
    }

    /// Rooms enclosed by the model's walls.
    public func detectRooms() -> [DetectedRoom] { RoomDetector.rooms(walls: walls) }

    /// All roofs with their world transforms.
    public var roofs: [(spec: RoofSpec, transform: Transform)] {
        allEntities.compactMap { e in e.content.roof.map { (spec: $0, transform: worldTransform(of: e.id)) } }
    }

    /// Ceiling height above a world point on a level: the lowest roof underside over it,
    /// else the smallest height of walls on that level, else the level height.
    public func ceilingHeight(at p: Vec2, level: Level) -> Double {
        ceilingHeightSampler(level: level)(p)
    }

    /// A closure answering `ceilingHeight(at:level:)` for many points: roofs, their inverse
    /// transforms and the level's wall heights are gathered once instead of per sample.
    public func ceilingHeightSampler(level: Level) -> (Vec2) -> Double {
        let roofs = self.roofs.map { (spec: $0.spec, transform: $0.transform, inverse: $0.transform.inverse) }
        let heights = walls.filter { abs($0.transform.apply(toPoint: Vec3(0, 0, $0.spec.baseZ)).z - level.elevation) <= 50 }.map(\.spec.height)
        let fallback = heights.min() ?? level.height
        let elevation = level.elevation
        return { p in
            var best: Double? = nil
            for (roof, t, inv) in roofs {
                let local = inv.apply(toPoint: Vec3(p.x, p.y, elevation))
                guard let h = roof.height(at: local.xy) else { continue }
                let worldZ = t.apply(toPoint: Vec3(local.x, local.y, roof.baseZ + h)).z
                let clear = worldZ - elevation
                if clear > 0, best == nil || clear < best! { best = clear }
            }
            return best ?? fallback
        }
    }

    /// Gross internal area (BRA, NS 3940) of a level: the area inside the exterior walls'
    /// inner faces, counting only where the ceiling is at least 1.9 m high.
    public func grossInternalArea(level: Level) -> Double {
        var total = 0.0
        let ceiling = ceilingHeightSampler(level: level)
        let roofs = self.roofs
        for (spec, t) in walls where spec.isExterior && spec.closed {
            guard abs(t.apply(toPoint: Vec3(0, 0, spec.baseZ)).z - level.elevation) <= 50 else { continue }
            let out = WallGenerator.generate(spec)
            guard let inner = out.footprint.holes.first else { continue }
            let ring = inner.map { t.apply(toPoint: Vec3($0.x, $0.y, spec.baseZ)).xy }
            let poly = Polygon2(outer: ring).normalized()
            if roofs.isEmpty {
                total += poly.area
            } else {
                // Sample on a 25 mm grid for the 1.9 m rule (a coarse grid jumps a whole row at a time).
                let (lo, hi) = poly.bounds
                let step = 25.0
                var count = 0, inside = 0
                var y = lo.y + step / 2
                while y < hi.y {
                    var x = lo.x + step / 2
                    while x < hi.x {
                        let q = Vec2(x, y)
                        if poly.contains(q) {
                            inside += 1
                            if ceiling(q) >= 1900 { count += 1 }
                        }
                        x += step
                    }
                    y += step
                }
                total += inside > 0 ? poly.area * Double(count) / Double(inside) : poly.area
            }
        }
        return total
    }

    /// False when the entity or one of its parents is on a hidden tag.
    public func isVisible(_ id: EntityID) -> Bool {
        let hidden = Set(settings.tags.filter { !$0.visible }.map(\.id))
        guard !hidden.isEmpty else { return true }
        var current: EntityID? = id
        while let c = current, let e = entities[c] {
            if let t = e.tag, hidden.contains(t) { return false }
            current = e.parent
        }
        return true
    }

    /// Entities that have something to draw, root included when it has loose geometry.
    public var drawableEntities: [Entity] {
        var out: [Entity] = []
        if !root.geometry.isEmpty { out.append(root) }
        out += allEntities.filter { $0.localMesh() != nil }
        return out
    }

    // MARK: - Mutation primitives (used by Change.apply)

    mutating func insert(_ entity: Entity, parent: EntityID, at index: Int) {
        precondition(entities[parent] != nil, "parent must exist")
        precondition(entities[entity.id] == nil, "entity already present")
        var e = entity
        e.parent = parent
        entities[e.id] = e
        entities[parent]!.children.insert(e.id, at: min(index, entities[parent]!.children.count))
    }

    mutating func remove(_ id: EntityID) {
        guard let e = entities[id], id != rootID else { return }
        precondition(e.children.isEmpty, "remove children first")
        if let p = e.parent { entities[p]?.children.removeAll { $0 == id } }
        entities[id] = nil
    }

    mutating func update(_ id: EntityID, _ body: (inout Entity) -> Void) {
        guard var e = entities[id] else { return }
        body(&e)
        entities[id] = e
    }

    // MARK: - Picking

    public struct Hit: Sendable, Equatable {
        public var entity: EntityID
        public var t: Double
        public var point: Vec3
        /// The physical part hit (index into the entity's mesh parts), when it has parts.
        public var part: Int? = nil
    }

    /// Nearest entity hit by a world-space ray, ignoring the root and groups themselves.
    public func pick(_ ray: Ray) -> Hit? { pick(ray, where: { _ in true }) }

    /// Nearest hit among the entities `include` accepts.
    public func pick(_ ray: Ray, where include: (Entity) -> Bool) -> Hit? {
        var best: Hit? = nil
        // Filter first: building each entity's mesh (and its bounds) is the expensive part.
        var candidates = allEntities.filter { include($0) && isVisible($0.id) }
        if include(root), !root.geometry.isEmpty { candidates.insert(root, at: 0) }
        for e in candidates {
            guard let mesh = e.localMesh() else { continue }
            let world = worldTransform(of: e.id)
            guard mesh.bounds.transformed(by: world).intersect(ray) != nil else { continue }
            let local = world.inverse.apply(to: ray)
            // Local ray direction may be scaled; recompute t in world space from the hit point.
            if let hit = mesh.intersect(local) {
                let p = world.apply(toPoint: local.point(at: hit.t))
                let t = ray.closestParameter(to: p)
                if t >= 0, best == nil || t < best!.t {
                    best = Hit(entity: e.id, t: t, point: p, part: mesh.part(ofTriangle: hit.triangle))
                }
            }
        }
        return best
    }
}

extension PriceEntry {
    /// Indicative Norwegian builder's-merchant prices (NOK incl. VAT, 2026), for estimates only.
    public static let defaults: [PriceEntry] = [
        PriceEntry(id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!, match: "C24 48×98", price: 39),
        PriceEntry(id: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!, match: "C24 48×148", price: 62),
        PriceEntry(id: UUID(uuidString: "00000000-0000-0000-0000-000000000003")!, match: "C24 48×198", price: 89),
        PriceEntry(id: UUID(uuidString: "00000000-0000-0000-0000-000000000004")!, match: "gips", price: 75),
        PriceEntry(id: UUID(uuidString: "00000000-0000-0000-0000-000000000005")!, match: "melamin", price: 260),
        PriceEntry(id: UUID(uuidString: "00000000-0000-0000-0000-000000000006")!, match: "MDF", price: 420),
        PriceEntry(id: UUID(uuidString: "00000000-0000-0000-0000-000000000007")!, match: "benkeplate", price: 1900),
        PriceEntry(id: UUID(uuidString: "00000000-0000-0000-0000-000000000008")!, match: "kryssfiner", price: 330),
        PriceEntry(id: UUID(uuidString: "00000000-0000-0000-0000-000000000009")!, match: "trappetrinn", price: 1400),
        PriceEntry(id: UUID(uuidString: "00000000-0000-0000-0000-00000000000A")!, match: "håndløper", price: 180),
        PriceEntry(id: UUID(uuidString: "00000000-0000-0000-0000-00000000000B")!, match: "håndlist", price: 160),
        PriceEntry(id: UUID(uuidString: "00000000-0000-0000-0000-00000000000C")!, match: "spile", price: 45),
        PriceEntry(id: UUID(uuidString: "00000000-0000-0000-0000-00000000000D")!, match: "stolpe", price: 120),
        PriceEntry(id: UUID(uuidString: "00000000-0000-0000-0000-00000000000E")!, match: "gulvlist", price: 55),
        PriceEntry(id: UUID(uuidString: "00000000-0000-0000-0000-00000000000F")!, match: "isolasjon", price: 70),
        PriceEntry(id: UUID(uuidString: "00000000-0000-0000-0000-000000000010")!, match: "hengsler", price: 65),
        PriceEntry(id: UUID(uuidString: "00000000-0000-0000-0000-000000000011")!, match: "skuffeskinner", price: 420),
        PriceEntry(id: UUID(uuidString: "00000000-0000-0000-0000-000000000012")!, match: "håndtak", price: 120),
        PriceEntry(id: UUID(uuidString: "00000000-0000-0000-0000-000000000013")!, match: "glass", price: 2800),
    ]
}


/// An infinite construction line through `point` along `direction` (world space).
public struct Guide: Sendable, Equatable, Codable, Identifiable, Hashable {
    public var id: UUID
    public var point: Vec3
    public var direction: Vec3
    public init(id: UUID = UUID(), point: Vec3, direction: Vec3) {
        self.id = id
        self.point = point
        self.direction = direction.normalized
    }
}

extension Model {
    /// A copy holding only `ids` with everything inside them, and the groups they sit in (so
    /// their placement is kept): what an export of the selection works from. Settings, levels
    /// and assets come along unchanged.
    public func subset(keeping ids: Set<EntityID>) -> Model {
        var keep = Set<EntityID>()
        func down(_ id: EntityID) {
            guard keep.insert(id).inserted else { return }
            for c in entities[id]?.children ?? [] { down(c) }
        }
        for id in ids where entities[id] != nil {
            down(id)
            var p = entities[id]?.parent
            while let a = p { keep.insert(a); p = entities[a]?.parent }
        }
        keep.insert(rootID)
        var out = self
        out.entities = entities.filter { keep.contains($0.key) }.mapValues { e in
            var e = e
            e.children = e.children.filter { keep.contains($0) }
            return e
        }
        return out
    }
}
