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
        var spec = SlabSpec(outline: room.polygon.outer, holes: room.polygon.holes, thickness: thickness, topZ: room.z + thickness, construction: .finish)
        spec.finishName = material.name
        var e = Entity(name: entityName(name), content: .parametric(.slab(spec)))
        e.materials = [0: material.id, 1: material.id, 2: material.id]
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
        for old in tx.model.allEntities where old.name == e.name && old.content.slab?.construction == .finish { tx.remove(old.id) }
        return tx.insert(e)
    }
}
