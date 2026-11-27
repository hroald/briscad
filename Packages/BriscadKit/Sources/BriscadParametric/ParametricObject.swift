import BriscadCore
import BriscadGeometry

/// Semantic building objects. Each case carries its parameters; generators turn them
/// into geometry, quantities and facts.
public enum ParametricObject: Codable, Sendable, Equatable {
    case wall(WallSpec)
    case roof(RoofSpec)
    case stair(StairSpec)

    public var title: String {
        switch self {
        case .wall: "Vegg"
        case .roof: "Tak"
        case .stair: "Trapp"
        }
    }

    public func mesh() -> TriMesh {
        switch self {
        case .wall(let spec): WallGenerator.generate(spec).mesh
        case .roof(let spec): RoofGenerator.mesh(spec)
        case .stair(let spec): StairGenerator.generate(spec).mesh
        }
    }

    public var stair: StairSpec? { if case .stair(let s) = self { s } else { nil } }

    public func snapPoints() -> [Vec3] {
        switch self {
        case .wall(let spec): WallGenerator.generate(spec).snapPoints
        case .roof(let spec): RoofGenerator.snapPoints(spec)
        case .stair(let spec): StairGenerator.generate(spec).snapPoints
        }
    }
}
