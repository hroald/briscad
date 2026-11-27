import BriscadCore
import BriscadGeometry
import BriscadParametric
import Foundation

extension TransactionBuilder {
    /// Brings dependent objects up to date after the recorded changes: objects hung on a
    /// host that moved move with it, and finishes derived from rooms are rebuilt when walls
    /// changed. Runs once per transaction, before it is committed.
    public mutating func resolveDependencies() {
        var moved: [EntityID: (old: Transform, new: Transform)] = [:]
        var touched = Set<EntityID>()
        var wallsChanged = false
        for c in transaction.changes {
            switch c {
            case .setTransform(let id, let o, let n):
                if let prev = moved[id] { moved[id] = (prev.old, n) } else { moved[id] = (o, n) }
                touched.insert(id)
                if model[id]?.content.wall != nil { wallsChanged = true }
            case .setContent(let id, let o, let n):
                if o.wall != nil || n.wall != nil { wallsChanged = true }
                _ = id
            case .insert(let e, _, _), .remove(let e, _, _):
                if e.content.wall != nil { wallsChanged = true }
            default:
                break
            }
        }
        // Hosted objects follow their host (unless they were moved themselves).
        for (hostID, t) in moved {
            let delta = t.new * t.old.inverse
            for e in model.allEntities where e.links.host == hostID && !touched.contains(e.id) {
                setTransform(e.id, delta * e.transform)
            }
        }
        guard wallsChanged else { return }
        // Room-derived finishes and skirting are rebuilt from the room at their anchor.
        for e in model.allEntities {
            guard let a = e.links.roomAnchor else { continue }
            let point = Vec2(a.x, a.y)
            var fresh: Entity?
            if e.content.slab?.construction == .finish, let m = model.settings.material(e.materialID(slot: 0)) {
                fresh = FloorFinish.entity(for: model, at: point, z: a.z, material: m)
            } else if let w = e.content.wallFinish, let m = model.settings.material(e.materialID(slot: 0)) {
                fresh = WallFinish.entity(for: model, at: point, z: a.z, material: m, height: w.height)
            } else if let old = e.content.skirting {
                if let s = SkirtingBuilder.skirting(for: model, at: point, z: a.z, height: old.height, thickness: old.thickness) {
                    var spec = s
                    spec.material = old.material
                    fresh = Entity(name: e.name, content: .parametric(.skirting(spec)))
                }
            }
            if let fresh, fresh.content != e.content { setContent(e.id, fresh.content) }
        }
    }
}
