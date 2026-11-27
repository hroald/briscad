import BriscadCore
import BriscadGeometry
import BriscadModel

/// What can be selected: a whole entity (group, component, primitive) in the current
/// context, or a face or edge of the context's loose geometry.
public enum SelectionItem: Hashable, Sendable {
    case entity(EntityID)
    case face(EntityID, SketchMesh.FaceID)
    case edge(EntityID, SketchMesh.EdgeID)

    public var entity: EntityID {
        switch self {
        case .entity(let e), .face(let e, _), .edge(let e, _): e
        }
    }
}

extension Set where Element == SelectionItem {
    public var entities: Set<EntityID> {
        var out = Set<EntityID>()
        for item in self { if case .entity(let e) = item { out.insert(e) } }
        return out
    }
}
