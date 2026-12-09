import Foundation

/// A surface material: a colour, a procedural texture pattern and the size of one texture
/// tile in millimetres. Materials are referenced by id; the built-in library covers the
/// usual Norwegian house surfaces.
public struct Material: Codable, Sendable, Equatable, Hashable, Identifiable {
    public enum Pattern: String, Codable, Sendable, CaseIterable {
        case plain, plaster, woodPlanks, oak, tiles, concrete, brick, cladding, shadowBoards, decking, roofTiles, stone, steel, blackGlass, image, slats
    }

    public var id: String
    public var name: String
    /// Linear RGBA; alpha below 1 makes the material translucent (glass).
    public var color: SIMD4<Float>
    public var pattern: Pattern
    /// Millimetres covered by one texture tile.
    public var scale: Double
    /// Image texture (colour/albedo map): a file name in the document's assets.
    public var imageAsset: String?
    /// Repeat the image mirrored, so a texture that is not seamless shows no hard joins.
    public var mirrorTiling: Bool?
    /// Physically based surface for renderers: microfacet roughness (0 mirror … 1 matt) and
    /// metalness (0 dielectric, 1 metal). Nil uses a guess from the pattern.
    public var roughness: Float?
    public var metallic: Float?
    /// A light-emitting surface (lamp diffuser): luminance relative to a lit white wall. The
    /// viewport draws it unlit; exports mark it emissive.
    public var emission: Float?
    /// Further maps that go with `imageAsset` (asset file names): tangent-space normal map and
    /// roughness map, for renderers that use them.
    public var normalAsset: String?
    public var roughnessAsset: String?
    /// The image is mapped by the mesh's own texture coordinates (imported models) rather than
    /// projected at `scale`.
    public var uvMapped: Bool?

    public init(id: String, name: String, color: SIMD4<Float>, pattern: Pattern = .plain, scale: Double = 1000, imageAsset: String? = nil) {
        self.id = id
        self.name = name
        self.color = color
        self.pattern = imageAsset == nil ? pattern : .image
        self.scale = scale
        self.imageAsset = imageAsset
    }

    public var isTranslucent: Bool { color.w < 0.999 }
    public var isEmissive: Bool { (emission ?? 0) > 0 }

    /// Roughness for renderers: the stored value, else a guess from the kind of surface.
    public var pbrRoughness: Float {
        if let roughness { return roughness }
        switch pattern {
        case .blackGlass: return 0.05
        case .steel: return 0.3
        case .tiles, .stone: return 0.35
        case .oak, .woodPlanks, .slats, .decking: return 0.55
        default: return isTranslucent ? 0.05 : 0.8
        }
    }
    public var pbrMetallic: Float { metallic ?? (pattern == .steel ? 0.9 : 0) }

    /// A copy with physically based surface values set.
    public func pbr(roughness: Float? = nil, metallic: Float? = nil, emission: Float? = nil) -> Material {
        var m = self
        if let roughness { m.roughness = roughness }
        if let metallic { m.metallic = metallic }
        if let emission { m.emission = emission }
        return m
    }
    public var hasTexture: Bool { pattern != .plain }
}

public enum MaterialLibrary {
    public static let builtIn: [Material] = [
        Material(id: "plaster-white", name: "Gips hvit", color: SIMD4(0.93, 0.92, 0.89, 1), pattern: .plaster, scale: 1000),
        Material(id: "plaster-grey", name: "Gips lys grå", color: SIMD4(0.78, 0.78, 0.76, 1), pattern: .plaster, scale: 1000),
        Material(id: "plaster-sage", name: "Malt salviegrønn", color: SIMD4(0.62, 0.68, 0.58, 1), pattern: .plaster, scale: 1000),
        Material(id: "plaster-blue", name: "Malt støvblå", color: SIMD4(0.55, 0.63, 0.70, 1), pattern: .plaster, scale: 1000),
        Material(id: "cladding-dark", name: "Kledning mørk grå", color: SIMD4(0.27, 0.27, 0.26, 1), pattern: .cladding, scale: 1200),
        Material(id: "cladding-black", name: "Kledning sort", color: SIMD4(0.13, 0.13, 0.13, 1), pattern: .cladding, scale: 1200),
        Material(id: "cladding-wood", name: "Kledning ubehandlet", color: SIMD4(0.62, 0.50, 0.36, 1), pattern: .cladding, scale: 1200),
        Material(id: "cladding-white", name: "Kledning hvit", color: SIMD4(0.92, 0.92, 0.90, 1), pattern: .cladding, scale: 1200),
        Material(id: "cladding-yellow", name: "Kledning okergul", color: SIMD4(0.80, 0.60, 0.24, 1), pattern: .cladding, scale: 1200),
        // Stående dobbelfals rettkant 22 × 98 (Concise-type): 85 mm dekkbredde, skyggefuge, sagskåret.
        Material(id: "dobbelfals-gra", name: "Dobbelfals rettkant grå", color: SIMD4(0.50, 0.49, 0.46, 1), pattern: .shadowBoards, scale: 850),
        Material(id: "dobbelfals-brun", name: "Dobbelfals rettkant brun", color: SIMD4(0.40, 0.31, 0.23, 1), pattern: .shadowBoards, scale: 850),
        Material(id: "dobbelfals-sort", name: "Dobbelfals rettkant sort", color: SIMD4(0.13, 0.13, 0.13, 1), pattern: .shadowBoards, scale: 850),
        Material(id: "dobbelfals-natur", name: "Dobbelfals rettkant natur", color: SIMD4(0.78, 0.65, 0.47, 1), pattern: .shadowBoards, scale: 850),
        Material(id: "oak-floor", name: "Eikeparkett", color: SIMD4(0.74, 0.60, 0.41, 1), pattern: .woodPlanks, scale: 1120),
        Material(id: "ash-floor", name: "Askeparkett lys", color: SIMD4(0.86, 0.78, 0.63, 1), pattern: .woodPlanks, scale: 1120),
        Material(id: "walnut-floor", name: "Valnøttparkett", color: SIMD4(0.42, 0.30, 0.22, 1), pattern: .woodPlanks, scale: 1120),
        // Trim boards (vindskier, foringer): long grain, no board joints.
        Material(id: "trim-wood", name: "Listverk tre", color: SIMD4(0.62, 0.50, 0.36, 1), pattern: .oak, scale: 900),
        Material(id: "trim-brown", name: "Listverk brun", color: SIMD4(0.42, 0.33, 0.24, 1), pattern: .oak, scale: 900),
        // Spilepanel (Snapwall Deco type): 600 wide sheets, 9 oak slats on black felt, 15 mm gaps.
        Material(id: "spilepanel-eik", name: "Spilepanel eik natur", color: SIMD4(0.74, 0.58, 0.40, 1), pattern: .slats, scale: 600),
        Material(id: "spilepanel-valnott", name: "Spilepanel valnøtt", color: SIMD4(0.42, 0.30, 0.21, 1), pattern: .slats, scale: 600),
        Material(id: "spilepanel-hvitlasert", name: "Spilepanel hvitlasert eik", color: SIMD4(0.86, 0.80, 0.70, 1), pattern: .slats, scale: 600),
        Material(id: "walnut-solid", name: "Valnøtt heltre", color: SIMD4(0.40, 0.25, 0.16, 1), pattern: .oak, scale: 700),
        Material(id: "oak", name: "Eik", color: SIMD4(0.73, 0.57, 0.38, 1), pattern: .oak, scale: 600),
        // Heat-treated oak: dark brown right through, stable in damp rooms.
        Material(id: "thermo-oak", name: "Termoeik", color: SIMD4(0.40, 0.26, 0.16, 1), pattern: .oak, scale: 600),
        Material(id: "birch", name: "Bjørk", color: SIMD4(0.86, 0.75, 0.58, 1), pattern: .oak, scale: 500),
        Material(id: "pine", name: "Furu", color: SIMD4(0.85, 0.70, 0.48, 1), pattern: .oak, scale: 600),
        Material(id: "tiles-white", name: "Fliser hvite", color: SIMD4(0.92, 0.92, 0.90, 1), pattern: .tiles, scale: 1200),
        Material(id: "tiles-grey", name: "Fliser grå", color: SIMD4(0.58, 0.58, 0.57, 1), pattern: .tiles, scale: 1200),
        Material(id: "tiles-black", name: "Fliser sort", color: SIMD4(0.20, 0.20, 0.21, 1), pattern: .tiles, scale: 1200),
        Material(id: "concrete", name: "Betong", color: SIMD4(0.62, 0.62, 0.60, 1), pattern: .concrete, scale: 1500),
        Material(id: "brick", name: "Tegl", color: SIMD4(0.60, 0.34, 0.27, 1), pattern: .brick, scale: 920),
        Material(id: "grass", name: "Plen", color: SIMD4(0.36, 0.47, 0.25, 1), pattern: .plaster, scale: 800),
        Material(id: "gravel", name: "Grus", color: SIMD4(0.62, 0.60, 0.56, 1), pattern: .concrete, scale: 600),
        Material(id: "decking", name: "Terrassebord", color: SIMD4(0.64, 0.51, 0.36, 1), pattern: .decking, scale: 1200),
        Material(id: "roof-tiles-dark", name: "Takstein sort", color: SIMD4(0.21, 0.21, 0.22, 1), pattern: .roofTiles, scale: 1200),
        Material(id: "roof-tiles-red", name: "Takstein rød", color: SIMD4(0.55, 0.28, 0.20, 1), pattern: .roofTiles, scale: 1200),
        Material(id: "stone-light", name: "Kvarts lys", color: SIMD4(0.90, 0.89, 0.86, 1), pattern: .stone, scale: 1500),
        Material(id: "stone-dark", name: "Granitt mørk", color: SIMD4(0.28, 0.28, 0.29, 1), pattern: .stone, scale: 1500),
        Material(id: "marble", name: "Marmor", color: SIMD4(0.93, 0.92, 0.90, 1), pattern: .stone, scale: 1500),
        Material(id: "front-white", name: "Front matt hvit", color: SIMD4(0.95, 0.95, 0.93, 1)),
        Material(id: "front-black", name: "Front matt sort", color: SIMD4(0.15, 0.15, 0.16, 1)),
        Material(id: "front-sage", name: "Front salviegrønn", color: SIMD4(0.58, 0.64, 0.55, 1)),
        Material(id: "front-oak", name: "Front eik finér", color: SIMD4(0.72, 0.57, 0.39, 1), pattern: .oak, scale: 600),
        Material(id: "front-walnut", name: "Front valnøtt", color: SIMD4(0.40, 0.29, 0.21, 1), pattern: .oak, scale: 600),
        Material(id: "melamine-white", name: "Melamin hvit", color: SIMD4(0.94, 0.94, 0.93, 1)),
        Material(id: "laminate-grey", name: "Laminat lys grå", color: SIMD4(0.76, 0.76, 0.75, 1)),
        Material(id: "black-glass", name: "Sort glass", color: SIMD4(0.07, 0.07, 0.08, 1), pattern: .blackGlass, scale: 400),
        Material(id: "steel", name: "Rustfritt stål", color: SIMD4(0.70, 0.71, 0.72, 1), pattern: .steel, scale: 400),
        Material(id: "glass", name: "Glass", color: SIMD4(0.70, 0.84, 0.88, 0.32)),
        Material(id: "clearance", name: "Frihøyde (markering)", color: SIMD4(0.95, 0.45, 0.25, 0.18)),
        Material(id: "paint-white", name: "Maling hvit", color: SIMD4(0.96, 0.96, 0.95, 1)),
        Material(id: "paint-black", name: "Maling sort", color: SIMD4(0.05, 0.05, 0.055, 1)),
        Material(id: "paint-anthracite", name: "Maling antrasitt", color: SIMD4(0.24, 0.25, 0.26, 1)),
        // Furnishing.
        Material(id: "textile-offwhite", name: "Tekstil bouclé offwhite", color: SIMD4(0.78, 0.75, 0.69, 1), pattern: .plaster, scale: 250).pbr(roughness: 0.95),
        Material(id: "textile-grey", name: "Tekstil grå", color: SIMD4(0.36, 0.36, 0.35, 1), pattern: .plaster, scale: 250).pbr(roughness: 0.95),
        Material(id: "textile-sand", name: "Tekstil sand", color: SIMD4(0.58, 0.49, 0.38, 1), pattern: .plaster, scale: 250).pbr(roughness: 0.95),
        Material(id: "textile-olive", name: "Tekstil olivengrønn", color: SIMD4(0.30, 0.33, 0.22, 1), pattern: .plaster, scale: 250).pbr(roughness: 0.95),
        Material(id: "textile-rust", name: "Tekstil rust", color: SIMD4(0.50, 0.22, 0.12, 1), pattern: .plaster, scale: 250).pbr(roughness: 0.95),
        Material(id: "linen-white", name: "Lin hvit", color: SIMD4(0.88, 0.87, 0.84, 1), pattern: .plaster, scale: 400).pbr(roughness: 0.9),
        Material(id: "wool-rug", name: "Ullteppe naturhvit", color: SIMD4(0.74, 0.70, 0.62, 1), pattern: .plaster, scale: 200).pbr(roughness: 1),
        Material(id: "leather-cognac", name: "Skinn konjakk", color: SIMD4(0.42, 0.22, 0.10, 1), pattern: .plaster, scale: 400).pbr(roughness: 0.5),
        Material(id: "appliance-white", name: "Hvitevare hvit emalje", color: SIMD4(0.93, 0.93, 0.92, 1)).pbr(roughness: 0.25),
        Material(id: "ceramic-white", name: "Keramikk hvit", color: SIMD4(0.90, 0.89, 0.86, 1)).pbr(roughness: 0.3),
        Material(id: "soil", name: "Jord", color: SIMD4(0.16, 0.11, 0.08, 1), pattern: .concrete, scale: 300).pbr(roughness: 1),
        Material(id: "foliage", name: "Bladverk", color: SIMD4(0.13, 0.27, 0.10, 1), pattern: .plaster, scale: 200).pbr(roughness: 0.6),
        Material(id: "brass", name: "Messing børstet", color: SIMD4(0.72, 0.55, 0.30, 1), pattern: .steel, scale: 400).pbr(roughness: 0.35, metallic: 1),
        Material(id: "conduit-grey", name: "Trekkerør grå", color: SIMD4(0.55, 0.56, 0.57, 1)).pbr(roughness: 0.6),
        Material(id: "steel-black", name: "Stål sort (varmebestandig lakk)", color: SIMD4(0.035, 0.035, 0.038, 1)).pbr(roughness: 0.55, metallic: 0.6),
        Material(id: "stove-glass", name: "Ildfast glass", color: SIMD4(0.20, 0.17, 0.15, 0.35)).pbr(roughness: 0.05),
        Material(id: "fire-glow", name: "Flammer (lysende)", color: SIMD4(1.0, 0.45, 0.12, 1)).pbr(roughness: 1, emission: 2),
        // Light: diffusers and lamp shades give off light.
        Material(id: "lamp-opal", name: "Opalglass (lysende)", color: SIMD4(1.0, 0.92, 0.80, 1)).pbr(roughness: 0.2, emission: 1),
        Material(id: "lamp-shade-linen", name: "Lampeskjerm lin (lysende)", color: SIMD4(0.98, 0.88, 0.72, 1)).pbr(roughness: 0.9, emission: 0.6),
    ]

    private static let byID: [String: Material] = Dictionary(uniqueKeysWithValues: builtIn.map { ($0.id, $0) })

    public static func material(_ id: String?) -> Material? { id.flatMap { byID[$0] } }
}
