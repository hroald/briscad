import BriscadCore
import BriscadGeometry

/// Semantic building objects. Each case carries its parameters; generators turn them
/// into geometry, quantities and facts.
public enum ParametricObject: Codable, Sendable, Equatable, Hashable {
    case wall(WallSpec)
    case roof(RoofSpec)
    case stair(StairSpec)
    case slab(SlabSpec)
    case cabinet(CabinetSpec)
    case dimension(DimensionSpec)
    case sketch(Sketch2D)
    case railing(RailingSpec)
    case skirting(SkirtingSpec)
    case wallFinish(WallFinishSpec)
    case text(TextLabelSpec)
    case shelving(ShelvingSpec)
    case tray(TraySpec)
    case sanitary(SanitarySpec)
    case equipment(EquipmentSpec)
    case duct(DuctSpec)
    case airTerminal(AirTerminalSpec)
    case furniture(FurnitureSpec)
    case light(LightSpec)
    case fireplace(FireplaceSpec)
    case cable(CableSpec)
    case electrical(ElectricalDeviceSpec)

    public var title: String {
        switch self {
        case .wall: "Vegg"
        case .roof: "Tak"
        case .stair: "Trapp"
        case .slab: "Dekke"
        case .cabinet(let c): c.kind.title
        case .dimension: "Mål"
        case .sketch: "Skisse"
        case .railing: "Rekkverk"
        case .skirting: "Gulvlist"
        case .wallFinish: "Veggkledning"
        case .text: "Tekst"
        case .shelving: "Hylle"
        case .tray: "Brett"
        case .sanitary(let s): s.kind.title
        case .equipment(let s): s.kind.title
        case .duct(let s): "Kanal \(s.system.title.lowercased()) Ø\(Int(s.diameter))"
        case .airTerminal(let s): s.title
        case .furniture(let s): s.kind.title
        case .light(let s): s.title
        case .fireplace(let s): s.title
        case .cable(let s): "Kabel \(s.role.title.lowercased())"
        case .electrical(let s): s.title
        }
    }

    /// Cached geometry; see `MeshCache`.
    public func mesh() -> TriMesh { MeshCache.shared.mesh(for: self) }

    public func snapPoints() -> [Vec3] { MeshCache.shared.snapPoints(for: self) }

    func generateMesh() -> TriMesh {
        switch self {
        case .wall(let spec): WallGenerator.generate(spec).mesh
        case .roof(let spec): RoofGenerator.mesh(spec)
        case .stair(let spec): StairGenerator.generate(spec).mesh
        case .slab(let spec): SlabGenerator.mesh(spec)
        case .cabinet(let spec): CabinetGenerator.mesh(spec)
        case .dimension(let spec): DimensionGenerator.mesh(spec)
        case .sketch(let spec): SketchGenerator.mesh(spec)
        case .railing(let spec): RailingGenerator.generate(spec).mesh
        case .skirting(let spec): SkirtingGenerator.mesh(spec)
        case .wallFinish(let spec): WallFinishGenerator.mesh(spec)
        case .text: TriMesh()
        case .shelving(let spec): ShelvingGenerator.mesh(spec)
        case .tray(let spec): TrayGenerator.mesh(spec)
        case .sanitary(let spec): SanitaryGenerator.mesh(spec)
        case .equipment(let spec): EquipmentGenerator.mesh(spec)
        case .duct(let spec): DuctGenerator.mesh(spec)
        case .airTerminal(let spec): AirTerminalGenerator.mesh(spec)
        case .furniture(let spec): FurnitureGenerator.mesh(spec)
        case .light(let spec): LightGenerator.mesh(spec)
        case .fireplace(let spec): FireplaceGenerator.mesh(spec)
        case .cable(let spec): CableGenerator.mesh(spec)
        case .electrical(let spec): ElectricalDeviceGenerator.mesh(spec)
        }
    }

    /// Display colour (linear RGBA) for this kind of object.
    public var defaultColor: SIMD4<Float> {
        switch self {
        case .wall: SIMD4(0.93, 0.92, 0.89, 1)
        case .roof: SIMD4(0.35, 0.33, 0.32, 1)
        case .stair: SIMD4(0.80, 0.64, 0.42, 1)
        case .slab: SIMD4(0.86, 0.78, 0.64, 1)
        case .cabinet: SIMD4(0.96, 0.96, 0.94, 1)
        case .dimension: SIMD4(0.15, 0.15, 0.15, 1)
        case .sketch: SIMD4(0.15, 0.45, 0.9, 1)
        case .railing: SIMD4(0.24, 0.25, 0.26, 1)
        case .skirting: SIMD4(0.95, 0.95, 0.93, 1)
        case .wallFinish: SIMD4(0.92, 0.92, 0.90, 1)
        case .text: SIMD4(0.1, 0.1, 0.1, 1)
        case .shelving: SIMD4(0.42, 0.30, 0.21, 1)
        case .tray: SIMD4(0.55, 0.40, 0.25, 1)
        case .sanitary: SIMD4(0.96, 0.96, 0.95, 1)
        case .equipment: SIMD4(0.92, 0.92, 0.92, 1)
        case .duct: SIMD4(0.72, 0.73, 0.74, 1)
        case .airTerminal: SIMD4(0.96, 0.96, 0.96, 1)
        case .furniture: SIMD4(0.78, 0.74, 0.68, 1)
        case .light: SIMD4(0.96, 0.96, 0.95, 1)
        case .fireplace: SIMD4(0.08, 0.08, 0.08, 1)
        case .cable: SIMD4(0.85, 0.85, 0.84, 1)
        case .electrical: SIMD4(0.96, 0.96, 0.95, 1)
        }
    }

    public var stair: StairSpec? { if case .stair(let s) = self { s } else { nil } }

    func generateSnapPoints() -> [Vec3] {
        switch self {
        case .wall(let spec): WallGenerator.generate(spec).snapPoints
        case .roof(let spec): RoofGenerator.snapPoints(spec)
        case .stair(let spec): StairGenerator.generate(spec).snapPoints
        case .slab(let spec): SlabGenerator.snapPoints(spec)
        case .cabinet(let spec): CabinetGenerator.snapPoints(spec)
        case .dimension(let spec): DimensionGenerator.snapPoints(spec)
        case .sketch(let spec): SketchGenerator.snapPoints(spec)
        case .railing(let spec): RailingGenerator.generate(spec).snapPoints
        case .skirting(let spec): SkirtingGenerator.snapPoints(spec)
        case .wallFinish: []
        case .text(let spec): [spec.position]
        case .shelving(let spec): ShelvingGenerator.snapPoints(spec)
        case .tray(let spec): TrayGenerator.snapPoints(spec)
        case .sanitary(let spec): SanitaryGenerator.snapPoints(spec)
        case .equipment(let spec): EquipmentGenerator.snapPoints(spec)
        case .duct(let spec): DuctGenerator.snapPoints(spec)
        case .airTerminal: [.zero]
        case .furniture(let spec): FurnitureGenerator.snapPoints(spec)
        case .light(let spec): LightGenerator.snapPoints(spec)
        case .fireplace(let spec): FireplaceGenerator.snapPoints(spec)
        case .cable(let spec): spec.path
        case .electrical: [.zero]
        }
    }
}
