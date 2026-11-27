import BriscadCore
import BriscadGeometry
import BriscadParametric

/// What an entity is. M0 has boxes and raw meshes; parametric objects and
/// half-edge free geometry are added in later milestones.
/// A reference image (scan, photo, rasterised PDF page) lying on a floor plane.
public struct ImageUnderlay: Sendable, Equatable, Codable, Hashable {
    /// File name in the document's assets folder.
    public var asset: String
    /// Size on the floor, mm.
    public var width: Double
    public var height: Double
    public var opacity: Double
    public var pixelWidth: Int
    public var pixelHeight: Int

    public init(asset: String, width: Double, height: Double, opacity: Double = 0.7, pixelWidth: Int, pixelHeight: Int) {
        self.asset = asset
        self.width = width
        self.height = height
        self.opacity = opacity
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
    }
}

public enum EntityContent: Sendable, Equatable, Codable {
    case group
    case box(size: Vec3)
    case mesh(TriMesh)
    case parametric(ParametricObject)
    case image(ImageUnderlay)

    public var isGroup: Bool { if case .group = self { true } else { false } }

    public var image: ImageUnderlay? { if case .image(let i) = self { i } else { nil } }

    public var wall: WallSpec? {
        if case .parametric(.wall(let w)) = self { w } else { nil }
    }

    public var stair: StairSpec? {
        if case .parametric(.stair(let s)) = self { s } else { nil }
    }

    public var roof: RoofSpec? {
        if case .parametric(.roof(let r)) = self { r } else { nil }
    }

    public var slab: SlabSpec? {
        if case .parametric(.slab(let s)) = self { s } else { nil }
    }

    public var cabinet: CabinetSpec? {
        if case .parametric(.cabinet(let c)) = self { c } else { nil }
    }

    public var dimension: DimensionSpec? {
        if case .parametric(.dimension(let d)) = self { d } else { nil }
    }

    public var sketch: Sketch2D? {
        if case .parametric(.sketch(let s)) = self { s } else { nil }
    }

    /// Display colour, nil for the style default.
    public var defaultColor: SIMD4<Float>? {
        if case .parametric(let p) = self { p.defaultColor } else { nil }
    }

    /// Local-space mesh for this content, nil for pure groups.
    public func mesh() -> TriMesh? {
        switch self {
        case .group: nil
        case .box(let size): TriMesh.box(size: size)
        case .mesh(let m): m
        case .parametric(let p): p.mesh()
        case .image: nil
        }
    }

    /// Local-space points tools should snap to.
    public func snapPoints() -> [Vec3] {
        switch self {
        case .group, .mesh:
            return []
        case .box(let size):
            var out: [Vec3] = []
            for x in [0.0, size.x] { for y in [0.0, size.y] { for z in [0.0, size.z] { out.append(Vec3(x, y, z)) } } }
            return out
        case .parametric(let p):
            return p.snapPoints()
        case .image:
            return []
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
    /// Loose SketchUp-style geometry drawn in this entity's context (groups and the root).
    public var geometry: SketchMesh
    /// Painted colour (linear RGBA), overriding the type default.
    public var color: SIMD4<Float>?

    public init(
        id: EntityID = EntityID(),
        name: String,
        parent: EntityID? = nil,
        children: [EntityID] = [],
        transform: Transform = .identity,
        content: EntityContent,
        geometry: SketchMesh = SketchMesh()
    ) {
        self.id = id
        self.name = name
        self.parent = parent
        self.children = children
        self.transform = transform
        self.content = content
        self.geometry = geometry
    }

    /// Everything renderable in local space: primitive content plus sketch geometry.
    public func localMesh() -> TriMesh? {
        var m = content.mesh() ?? TriMesh()
        if !geometry.isEmpty { m.append(geometry.triMesh()) }
        return m.isEmpty ? nil : m
    }

    private enum CodingKeys: String, CodingKey { case id, name, parent, children, transform, content, geometry, color }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(EntityID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        parent = try c.decodeIfPresent(EntityID.self, forKey: .parent)
        children = try c.decodeIfPresent([EntityID].self, forKey: .children) ?? []
        transform = try c.decodeIfPresent(Transform.self, forKey: .transform) ?? .identity
        content = try c.decode(EntityContent.self, forKey: .content)
        geometry = try c.decodeIfPresent(SketchMesh.self, forKey: .geometry) ?? SketchMesh()
        if let rgba = try c.decodeIfPresent([Float].self, forKey: .color), rgba.count == 4 {
            color = SIMD4(rgba[0], rgba[1], rgba[2], rgba[3])
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encodeIfPresent(parent, forKey: .parent)
        if !children.isEmpty { try c.encode(children, forKey: .children) }
        if transform != .identity { try c.encode(transform, forKey: .transform) }
        try c.encode(content, forKey: .content)
        if !geometry.isEmpty { try c.encode(geometry, forKey: .geometry) }
        if let color { try c.encode([color.x, color.y, color.z, color.w], forKey: .color) }
    }

    /// Colour to draw with: painted, else the type default.
    public var displayColor: SIMD4<Float>? { color ?? content.defaultColor }
}
