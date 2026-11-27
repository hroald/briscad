import BriscadCore
import BriscadGeometry
import BriscadParametric

public struct ModelSettings: Sendable, Equatable, Codable {
    public var displayUnit: LengthUnit = .millimetres
    public init() {}
}

/// The complete document state as a value. Cheap to snapshot, trivial to diff.
public struct Model: Sendable, Equatable, Codable {
    public private(set) var rootID: EntityID
    public private(set) var entities: [EntityID: Entity]
    public var settings: ModelSettings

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
    }

    /// Nearest entity hit by a world-space ray, ignoring the root and groups themselves.
    public func pick(_ ray: Ray) -> Hit? {
        var best: Hit? = nil
        for e in drawableEntities {
            guard let mesh = e.localMesh() else { continue }
            let world = worldTransform(of: e.id)
            guard mesh.bounds.transformed(by: world).intersect(ray) != nil else { continue }
            let local = world.inverse.apply(to: ray)
            // Local ray direction may be scaled; recompute t in world space from the hit point.
            if let hit = mesh.intersect(local) {
                let p = world.apply(toPoint: local.point(at: hit.t))
                let t = ray.closestParameter(to: p)
                if t >= 0, best == nil || t < best!.t {
                    best = Hit(entity: e.id, t: t, point: p)
                }
            }
        }
        return best
    }
}
