import BriscadCore
import BriscadGeometry

/// What an entity is. M0 has boxes and raw meshes; parametric objects and
/// half-edge free geometry are added in later milestones.
public enum EntityContent: Sendable, Equatable, Codable {
    case group
    case box(size: Vec3)
    case mesh(TriMesh)

    public var isGroup: Bool { if case .group = self { true } else { false } }

    /// Local-space mesh for this content, nil for pure groups.
    public func mesh() -> TriMesh? {
        switch self {
        case .group: nil
        case .box(let size): TriMesh.box(size: size)
        case .mesh(let m): m
        }
    }
}

public struct Entity: Sendable, Equatable, Codable, Identifiable {
    public var id: EntityID
    public var name: String
    public var parent: EntityID?
    public var children: [EntityID]
    public var transform: Transform
    public var content: EntityContent

    public init(
        id: EntityID = EntityID(),
        name: String,
        parent: EntityID? = nil,
        children: [EntityID] = [],
        transform: Transform = .identity,
        content: EntityContent
    ) {
        self.id = id
        self.name = name
        self.parent = parent
        self.children = children
        self.transform = transform
        self.content = content
    }
}
