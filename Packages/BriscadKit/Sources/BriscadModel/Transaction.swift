import BriscadCore
import Foundation
import BriscadGeometry

/// One reversible primitive change. Transactions are lists of these.
public enum Change: Sendable, Equatable {
    case insert(Entity, parent: EntityID, index: Int)
    case remove(Entity, parent: EntityID, index: Int)
    case setTransform(EntityID, old: Transform, new: Transform)
    case setName(EntityID, old: String, new: String)
    case setContent(EntityID, old: EntityContent, new: EntityContent)
    case setGeometry(EntityID, old: SketchMesh, new: SketchMesh)
    case setSettings(old: ModelSettings, new: ModelSettings)
    case setColor(EntityID, old: SIMD4<Float>?, new: SIMD4<Float>?)
    case setMaterial(EntityID, slot: Int, old: String?, new: String?)
    case setAsset(name: String, old: Data?, new: Data?)
    case setTag(EntityID, old: UUID?, new: UUID?)
    case setLinks(EntityID, old: EntityLinks, new: EntityLinks)

    public var inverse: Change {
        switch self {
        case .insert(let e, let p, let i): .remove(e, parent: p, index: i)
        case .remove(let e, let p, let i): .insert(e, parent: p, index: i)
        case .setTransform(let id, let o, let n): .setTransform(id, old: n, new: o)
        case .setName(let id, let o, let n): .setName(id, old: n, new: o)
        case .setContent(let id, let o, let n): .setContent(id, old: n, new: o)
        case .setGeometry(let id, let o, let n): .setGeometry(id, old: n, new: o)
        case .setSettings(let o, let n): .setSettings(old: n, new: o)
        case .setColor(let id, let o, let n): .setColor(id, old: n, new: o)
        case .setMaterial(let id, let slot, let o, let n): .setMaterial(id, slot: slot, old: n, new: o)
        case .setAsset(let name, let o, let n): .setAsset(name: name, old: n, new: o)
        case .setTag(let id, let o, let n): .setTag(id, old: n, new: o)
        case .setLinks(let id, let o, let n): .setLinks(id, old: n, new: o)
        }
    }

    func apply(to model: inout Model) {
        switch self {
        case .insert(let e, let p, let i):
            var entity = e
            entity.children = []
            model.insert(entity, parent: p, at: i)
        case .remove(let e, _, _):
            model.remove(e.id)
        case .setTransform(let id, _, let n):
            model.update(id) { $0.transform = n }
        case .setName(let id, _, let n):
            model.update(id) { $0.name = n }
        case .setContent(let id, _, let n):
            model.update(id) { $0.content = n }
        case .setGeometry(let id, _, let n):
            model.update(id) { $0.geometry = n }
        case .setSettings(_, let n):
            model.settings = n
        case .setColor(let id, _, let n):
            model.update(id) { $0.color = n }
        case .setMaterial(let id, let slot, _, let n):
            model.update(id) { $0.materials[slot] = n }
        case .setAsset(let name, _, let n):
            model.assets[name] = n
        case .setTag(let id, _, let n):
            model.update(id) { $0.tag = n }
        case .setLinks(let id, _, let n):
            model.update(id) { $0.links = n }
        }
    }
}

public struct Transaction: Sendable, Equatable {
    public var name: String
    public var changes: [Change]

    public init(name: String, changes: [Change] = []) {
        self.name = name
        self.changes = changes
    }

    public var inverse: Transaction {
        Transaction(name: name, changes: changes.reversed().map(\.inverse))
    }

    public var isEmpty: Bool { changes.isEmpty }

    public func apply(to model: inout Model) {
        for c in changes { c.apply(to: &model) }
    }
}

/// Records changes while applying them to a working copy of the model, so every
/// recorded change carries the correct "old" value for undo.
public struct TransactionBuilder: ~Copyable {
    public private(set) var model: Model
    public private(set) var transaction: Transaction

    init(model: Model, name: String) {
        self.model = model
        self.transaction = Transaction(name: name)
    }

    /// A builder not tied to a document, for scripts and fixtures. Read `model` when done.
    public static func standalone(_ model: Model, name: String = "Script") -> TransactionBuilder {
        TransactionBuilder(model: model, name: name)
    }

    private mutating func record(_ change: Change) {
        change.apply(to: &model)
        transaction.changes.append(change)
    }

    @discardableResult
    public mutating func insert(_ entity: Entity, parent: EntityID? = nil, at index: Int? = nil) -> EntityID {
        let p = parent ?? model.rootID
        let i = index ?? (model[p]?.children.count ?? 0)
        record(.insert(entity, parent: p, index: i))
        return entity.id
    }

    /// Removes an entity and its whole subtree.
    public mutating func remove(_ id: EntityID) {
        guard let e = model[id], id != model.rootID, let p = e.parent else { return }
        for child in e.children { remove(child) }
        let index = model[p]?.children.firstIndex(of: id) ?? 0
        var snapshot = model[id]!
        snapshot.children = []
        record(.remove(snapshot, parent: p, index: index))
    }

    public mutating func setTransform(_ id: EntityID, _ new: Transform) {
        guard let e = model[id], e.transform != new else { return }
        record(.setTransform(id, old: e.transform, new: new))
    }

    public mutating func setName(_ id: EntityID, _ new: String) {
        guard let e = model[id], e.name != new else { return }
        record(.setName(id, old: e.name, new: new))
    }

    public mutating func setContent(_ id: EntityID, _ new: EntityContent) {
        guard let e = model[id], e.content != new else { return }
        record(.setContent(id, old: e.content, new: new))
        for other in instances(of: id) where other.content != new { record(.setContent(other.id, old: other.content, new: new)) }
    }

    public mutating func setGeometry(_ id: EntityID, _ new: SketchMesh) {
        guard let e = model[id], e.geometry != new else { return }
        record(.setGeometry(id, old: e.geometry, new: new))
        for other in instances(of: id) where other.geometry != new { record(.setGeometry(other.id, old: other.geometry, new: new)) }
    }

    public mutating func setLinks(_ id: EntityID, _ new: EntityLinks) {
        guard let e = model[id], e.links != new else { return }
        record(.setLinks(id, old: e.links, new: new))
    }

    /// Other instances of the component `id` belongs to.
    func instances(of id: EntityID) -> [Entity] {
        guard let c = model[id]?.links.componentID else { return [] }
        return model.allEntities.filter { $0.id != id && $0.links.componentID == c }
    }

    public mutating func setAsset(_ name: String, _ data: Data?) {
        guard model.assets[name] != data else { return }
        record(.setAsset(name: name, old: model.assets[name], new: data))
    }

    public mutating func setTag(_ id: EntityID, _ new: UUID?) {
        guard let e = model[id], e.tag != new else { return }
        record(.setTag(id, old: e.tag, new: new))
    }

    public mutating func setColor(_ id: EntityID, _ new: SIMD4<Float>?) {
        guard let e = model[id], e.color != new else { return }
        record(.setColor(id, old: e.color, new: new))
        for other in instances(of: id) where other.color != new { record(.setColor(other.id, old: other.color, new: new)) }
    }

    public mutating func setMaterial(_ id: EntityID, slot: Int, _ new: String?) {
        guard let e = model[id], e.materials[slot] != new else { return }
        record(.setMaterial(id, slot: slot, old: e.materials[slot], new: new))
        for other in instances(of: id) where other.materials[slot] != new { record(.setMaterial(other.id, slot: slot, old: other.materials[slot], new: new)) }
    }

    public mutating func setSettings(_ new: ModelSettings) {
        guard model.settings != new else { return }
        record(.setSettings(old: model.settings, new: new))
    }

    public mutating func modifySettings(_ body: (inout ModelSettings) -> Void) {
        var s = model.settings
        body(&s)
        setSettings(s)
    }

    /// Edits an entity's sketch geometry in place.
    public mutating func modifyGeometry(_ id: EntityID, _ body: (inout SketchMesh) -> Void) {
        guard var g = model[id]?.geometry else { return }
        body(&g)
        setGeometry(id, g)
    }

    consuming func finish() -> (Model, Transaction) { (model, transaction) }
}
