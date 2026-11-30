import Foundation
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
    /// A plain mesh (an imported model).
    public var isMesh: Bool { if case .mesh = self { true } else { false } }
    public var isBox: Bool { if case .box = self { true } else { false } }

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

    public var railing: RailingSpec? {
        if case .parametric(.railing(let r)) = self { r } else { nil }
    }

    public var skirting: SkirtingSpec? {
        if case .parametric(.skirting(let s)) = self { s } else { nil }
    }

    public var wallFinish: WallFinishSpec? {
        if case .parametric(.wallFinish(let w)) = self { w } else { nil }
    }

    public var equipment: EquipmentSpec? {
        if case .parametric(.equipment(let s)) = self { s } else { nil }
    }
    public var duct: DuctSpec? {
        if case .parametric(.duct(let s)) = self { s } else { nil }
    }
    public var airTerminal: AirTerminalSpec? {
        if case .parametric(.airTerminal(let s)) = self { s } else { nil }
    }
    public var sanitary: SanitarySpec? {
        if case .parametric(.sanitary(let s)) = self { s } else { nil }
    }
    public var furniture: FurnitureSpec? {
        if case .parametric(.furniture(let s)) = self { s } else { nil }
    }
    public var light: LightSpec? {
        if case .parametric(.light(let s)) = self { s } else { nil }
    }
    public var fireplace: FireplaceSpec? {
        if case .parametric(.fireplace(let s)) = self { s } else { nil }
    }
    public var cable: CableSpec? {
        if case .parametric(.cable(let s)) = self { s } else { nil }
    }
    public var electricalDevice: ElectricalDeviceSpec? {
        if case .parametric(.electrical(let s)) = self { s } else { nil }
    }
    public var tray: TraySpec? {
        if case .parametric(.tray(let s)) = self { s } else { nil }
    }
    public var shelving: ShelvingSpec? {
        if case .parametric(.shelving(let s)) = self { s } else { nil }
    }

    public var text: TextLabelSpec? {
        if case .parametric(.text(let t)) = self { t } else { nil }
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
    /// Material id per mesh slot (part of the object), overriding the type defaults.
    public var materials: [Int: String] = [:]
    /// Tag (layer) the entity is on; nil is untagged and always drawn.
    public var tag: UUID?
    /// Links to other objects: component definition, host and the room it was derived from.
    public var links = EntityLinks()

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

    private enum CodingKeys: String, CodingKey { case id, name, parent, children, transform, content, geometry, color, materials, tag, links }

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
        if let m = try c.decodeIfPresent([String: String].self, forKey: .materials) {
            for (k, v) in m { if let slot = Int(k) { materials[slot] = v } }
        }
        tag = try c.decodeIfPresent(UUID.self, forKey: .tag)
        links = try c.decodeIfPresent(EntityLinks.self, forKey: .links) ?? EntityLinks()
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
        try c.encodeIfPresent(tag, forKey: .tag)
        if links != EntityLinks() { try c.encode(links, forKey: .links) }
        if !materials.isEmpty { try c.encode(Dictionary(uniqueKeysWithValues: materials.map { (String($0.key), $0.value) }), forKey: .materials) }
    }

    /// Material id for a slot: painted, else the type default.
    public func materialID(slot: Int) -> String { materials[slot] ?? content.defaultMaterialID(slot: slot) }

    /// Colour to draw with: painted, else the type default.
    public var displayColor: SIMD4<Float>? { color ?? content.defaultColor }
}


extension EntityContent {
    /// Names of the material slots a mesh of this content uses, by slot index.
    public var materialSlotNames: [String] {
        switch self {
        case .parametric(let p):
            switch p {
            case .wall: ["Innside", "Utside", "Topp og ender", "Glass", "Dørblad", "Karm og sprosser", "Dørvridere"]
            case .slab: ["Gulv", "Himling", "Ytterkant", "Kant i åpninger"]
            case .roof: ["Taktekking", "Underside", "Takrenner og nedløp", "Vindskier", "Vindskibeslag"]
            case .stair: ["Trinn", "Vanger og opptrinn", "Håndløper og spiler", "Fri høyde", "Glass"]
            case .cabinet: ["Skrog", "Fronter", "Benkeplate", "Hvitevarer", "Sokkel", "Håndtak og stål", "Glass", "Hvitevarer hvit"]
            case .dimension, .sketch: []
            case .railing: ["Stolper og håndlist", "Glass"]
            case .skirting: ["List"]
            case .wallFinish: ["Overflate"]
            case .text: []
            case .shelving: ["Tre"]
            case .tray: ["Tre", "Gummiknotter", "Innhold", "Glass"]
            case .sanitary: ["Porselen", "Armatur", "Glass", "Møbel"]
            case .equipment: ["Kappe", "Stål og tilkoblinger", "Front"]
            case .duct: ["Kanal"]
            case .airTerminal: ["Ventil", "Spalte"]
            case .furniture: ["Tre", "Trekk", "Metall", "Tekstil", "Detalj"]
            case .light: ["Armatur", "Lysflate", "Metall", "Skjerm"]
            case .fireplace: ["Stål", "Glass", "Flamme", "Gulvplate"]
            case .cable: ["Trekkerør"]
            case .electrical: ["Ramme", "Vippe"]
            }
        case .box: ["Overflate"]
        case .group: []
        default: ["Overflate"]
        }
    }

    /// Built-in material for a slot when nothing is painted.
    public func defaultMaterialID(slot: Int) -> String {
        switch self {
        case .parametric(let p):
            switch p {
            case .wall(let w):
                switch slot {
                case 1: return w.isExterior ? "cladding-dark" : "plaster-white"
                case 3: return "glass"
                case 4: return "front-white"
                case 5: return "front-white"
                case 6: return "steel"
                default: return "plaster-white"
                }
            case .slab(let s):
                if s.construction == .worktop { return "stone-light" }
                if s.construction == .finish { return "oak-floor" }
                switch slot {
                case 1, 3: return "plaster-white"
                case 2: return s.construction == .concrete ? "concrete" : "plaster-white"
                default: return "oak-floor"
                }
            case .roof: return slot == 0 ? "roof-tiles-dark" : (slot == 2 ? "paint-black" : (slot == 3 ? "trim-wood" : (slot == 4 ? "steel" : "cladding-wood")))
            case .stair: return slot == 4 ? "glass" : (slot == 3 ? "clearance" : (slot == 2 ? "paint-anthracite" : "oak"))
            case .cabinet:
                switch slot {
                case 1: return "front-white"
                case 2: return "laminate-grey"
                case 3: return "black-glass"
                case 4: return "paint-anthracite"
                case 5: return "steel"
                case 6: return "glass"
                case 7: return "appliance-white"
                default: return "melamine-white"
                }
            case .dimension, .sketch: return "paint-anthracite"
            case .railing(let r): return slot == 1 ? "glass" : (r.infill == .slatWall ? "oak" : (r.infill == .glass || r.infill == .framelessGlass ? "paint-black" : "paint-white"))
            case .skirting: return "paint-white"
            case .wallFinish: return "tiles-white"
            case .text: return "paint-anthracite"
            case .shelving: return "oak"
            case .tray(let t): return slot == 1 ? "paint-black" : (slot == 2 ? "steel" : (slot == 3 ? "glass" : (t.material.lowercased().contains("termo") ? "thermo-oak" : "oak")))
            case .sanitary: return slot == 3 ? "front-oak" : (slot == 2 ? "glass" : (slot == 1 ? "steel" : "paint-white"))
            case .equipment(let e): return slot == 1 ? "steel" : (e.kind == .roofHood ? "paint-black" : (e.kind == .electricalPanel || slot == 2 ? "laminate-grey" : "paint-white"))
            case .duct(let d): return d.system.isInsulated ? "paint-black" : "steel"
            case .airTerminal(let t): return slot == 1 ? "paint-anthracite" : (t.exterior == true ? "paint-black" : "paint-white")
            case .furniture(let f):
                switch slot {
                case 0: return f.kind == .plant ? "soil" : "oak"
                case 1: return "textile-offwhite"
                case 2: return f.kind == .tv ? "black-glass" : (f.kind == .plant ? "foliage" : "paint-black")
                case 3: return f.kind == .rug ? "wool-rug" : (f.kind == .plant ? "foliage" : "linen-white")
                default: return f.kind == .plant ? "ceramic-white" : (f.kind == .bookcase ? "textile-sand" : "textile-sand")
                }
            case .cable: return "conduit-grey"
            case .electrical: return "paint-white"
            case .fireplace:
                switch slot {
                case 1: return "stove-glass"
                case 2: return "fire-glow"
                case 3: return "stone-dark"
                default: return "steel-black"
                }
            case .light(let l):
                switch slot {
                case 1: return l.kind.isPortable ? "lamp-shade-linen" : "lamp-opal"
                case 2: return l.kind.isPortable ? "brass" : "paint-white"
                case 3: return "paint-black"
                default: return "paint-white"
                }
            }
        default: return "plaster-white"
        }
    }
}


/// How an entity depends on others.
public struct EntityLinks: Sendable, Equatable, Codable, Hashable {
    /// Instances of one component share content, sketch geometry, colour and materials:
    /// editing one edits them all.
    public var componentID: UUID?
    /// The object this one hangs on (a cabinet on a wall): it moves when the host moves.
    public var host: EntityID?
    /// A finish or skirting derived from the room at this point (x, y, floor z): it is
    /// rebuilt when the walls change.
    public var roomAnchor: Vec3?
    public init(componentID: UUID? = nil, host: EntityID? = nil, roomAnchor: Vec3? = nil) {
        self.componentID = componentID
        self.host = host
        self.roomAnchor = roomAnchor
    }
}
