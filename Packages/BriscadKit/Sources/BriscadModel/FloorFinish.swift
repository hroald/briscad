import BriscadCore
import BriscadGeometry
import BriscadParametric
import Foundation

/// Floor finishes per room: a thin layer over the room's floor outline carrying its own
/// material, so one room can have herringbone parquet while the slab under the rest of
/// the storey keeps its own finish. Counted in m² in the quantities.
public enum FloorFinish {
    public static let thickness = 3.0

    public static func entityName(_ roomName: String) -> String { "Gulvbelegg \(roomName)" }

    /// Finish entity for the room containing `point` on the floor at `z`.
    public static func entity(for model: Model, at point: Vec2, z: Double, material: Material) -> Entity? {
        guard let room = model.detectRooms().first(where: { abs($0.z - z) <= 50 && $0.polygon.contains(point) }) else { return nil }
        let name = model.settings.annotation(for: room.polygon, z: room.z)?.name ?? "Rom \(room.id + 1)"
        // Openings in the floor under the room (stair wells, voids) are left open: the part of
        // each slab hole inside the room becomes a hole in the finish, pulled in a hair so it
        // never touches the room outline.
        var holes = room.polygon.holes
        for e in model.allEntities {
            guard let s = e.content.slab, s.construction != .finish, s.construction != .worktop else { continue }
            let t = model.worldTransform(of: e.id)
            guard abs(t.apply(toPoint: Vec3(0, 0, s.topZ)).z - room.z) <= 50 else { continue }
            for hole in s.holes {
                let world = hole.map { t.apply(toPoint: Vec3($0.x, $0.y, s.topZ)).xy }
                let inside = Polygon2(outer: world).clip(room.polygon.outer)
                guard inside.count >= 3, abs(Polygon2.signedArea(inside)) > 10_000 else { continue }
                let c = inside.reduce(Vec2.zero, +) / Double(inside.count)
                holes.append(inside.map { p in let d = c - p; return d.length > 2 ? p + d.normalized * 1 : p })
            }
        }
        var spec = SlabSpec(outline: room.polygon.outer, holes: holes, thickness: thickness, topZ: room.z + thickness, construction: .finish)
        spec.finishName = material.name
        var e = Entity(name: entityName(name), content: .parametric(.slab(spec)))
        e.materials = [0: material.id, 1: material.id, 2: material.id, 3: material.id]
        e.links.roomAnchor = Vec3(point.x, point.y, z)
        return e
    }

    /// Adds or replaces the finish of the room with this name (its annotation).
    @discardableResult
    public static func apply(_ material: Material, roomNamed name: String, into tx: inout TransactionBuilder) -> EntityID? {
        guard let ann = tx.model.settings.rooms.first(where: { $0.name == name }) else { return nil }
        return apply(material, at: ann.anchor, z: ann.z, into: &tx)
    }

    /// Adds or replaces the finish of the room at `point`.
    @discardableResult
    public static func apply(_ material: Material, at point: Vec2, z: Double, into tx: inout TransactionBuilder) -> EntityID? {
        guard let e = entity(for: tx.model, at: point, z: z, material: material) else { return nil }
        let top = e.content.slab?.topZ ?? 0
        for old in tx.model.allEntities where old.name == e.name && old.content.slab?.construction == .finish && abs((old.content.slab?.topZ ?? .infinity) - top) < 1 { tx.remove(old.id) }
        return tx.insert(e)
    }
}

/// Wall finishes per room: a lining on the inside of the room's walls (bathroom tiles, wet-room
/// boards, panelling) up to a height, with its doors and windows cut out.
public enum WallFinish {
    public static func entityName(_ roomName: String) -> String { "Veggkledning \(roomName)" }

    /// Finish entity for the room containing `point`; `height` nil runs it to the walls' top.
    public static func entity(for model: Model, at point: Vec2, z: Double, material: Material, height: Double? = nil) -> Entity? {
        guard let room = model.detectRooms().first(where: { abs($0.z - z) <= 50 && $0.polygon.contains(point) }) else { return nil }
        var ring = room.polygon.outer
        if Polygon2.signedArea(ring) < 0 { ring.reverse() }
        // Openings in the room's walls, mapped onto the outline's edges.
        struct Hole { var a: Vec2; var b: Vec2; var thick: Double; var sill: Double; var height: Double; var kind: WallOpening.Kind }
        var holes: [Hole] = []
        var wallTop = Double.infinity
        for e in model.allEntities {
            guard let w = e.content.wall else { continue }
            let t = model.worldTransform(of: e.id)
            guard abs(t.apply(toPoint: Vec3(0, 0, w.baseZ)).z - room.z) <= 50 else { continue }
            let faces = WallGenerator.generate(w).faceSegments.map { (t.apply(toPoint: Vec3($0.0.x, $0.0.y, 0)).xy, t.apply(toPoint: Vec3($0.1.x, $0.1.y, 0)).xy) }
            if faces.contains(where: { room.polygon.distanceToBoundary(($0.0 + $0.1) * 0.5) <= 1 }) { wallTop = min(wallTop, w.height) }
            for o in w.openings where o.segment < w.segmentCount {
                let (a, b) = w.segment(o.segment)
                let dir = (b - a).normalized
                let p0 = a + dir * o.offset, p1 = a + dir * (o.offset + o.width)
                holes.append(Hole(a: t.apply(toPoint: Vec3(p0.x, p0.y, 0)).xy, b: t.apply(toPoint: Vec3(p1.x, p1.y, 0)).xy,
                                  thick: w.thickness, sill: o.sill, height: o.height, kind: o.kind))
            }
        }
        let h = height ?? (wallTop.isFinite ? wallTop : 2400)
        var openings: [WallOpening] = []
        for i in 0..<ring.count {
            let a = ring[i], b = ring[(i + 1) % ring.count]
            let len = a.distance(to: b)
            guard len > 1 else { continue }
            let dir = (b - a) / len, n = dir.perpendicular
            for hole in holes {
                let u0 = (hole.a - a).dot(dir), u1 = (hole.b - a).dot(dir)
                let v0 = (hole.a - a).dot(n), v1 = (hole.b - a).dot(n)
                guard abs(v0) <= hole.thick + 30, abs(v1) <= hole.thick + 30 else { continue }
                let lo = max(0, min(u0, u1)), hi = min(len, max(u0, u1))
                guard hi - lo > 50, hole.sill < h else { continue }
                openings.append(WallOpening(kind: .opening, segment: i, offset: lo, width: hi - lo, height: min(hole.height, h - hole.sill), sill: hole.sill))
            }
        }
        let name = model.settings.annotation(for: room.polygon, z: room.z)?.name ?? "Rom \(room.id + 1)"
        var spec = WallFinishSpec(outline: ring, baseZ: room.z, height: h, openings: openings)
        spec.finishName = material.name
        var e = Entity(name: entityName(name), content: .parametric(.wallFinish(spec)))
        e.materials = [0: material.id]
        e.links.roomAnchor = Vec3(point.x, point.y, z)
        return e
    }

    @discardableResult
    public static func apply(_ material: Material, at point: Vec2, z: Double, height: Double? = nil, into tx: inout TransactionBuilder) -> EntityID? {
        guard let e = entity(for: tx.model, at: point, z: z, material: material, height: height) else { return nil }
        let z = e.content.wallFinish?.baseZ ?? 0
        for old in tx.model.allEntities where old.name == e.name && abs((old.content.wallFinish?.baseZ ?? .infinity) - z) < 1 { tx.remove(old.id) }
        return tx.insert(e)
    }

    @discardableResult
    public static func apply(_ material: Material, roomNamed name: String, height: Double? = nil, into tx: inout TransactionBuilder) -> EntityID? {
        guard let ann = tx.model.settings.rooms.first(where: { $0.name == name }) else { return nil }
        return apply(material, at: ann.anchor, z: ann.z, height: height, into: &tx)
    }
}
