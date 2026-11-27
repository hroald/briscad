import BriscadCore
import BriscadGeometry

/// Semantic building objects. Each case carries its parameters; generators turn them
/// into geometry, quantities and facts.
public enum ParametricObject: Codable, Sendable, Equatable {
    case wall(WallSpec)

    public var title: String {
        switch self { case .wall: "Vegg" }
    }

    public func mesh() -> TriMesh {
        switch self {
        case .wall(let spec): WallGenerator.generate(spec).mesh
        }
    }

    public func snapPoints() -> [Vec3] {
        switch self {
        case .wall(let spec): WallGenerator.generate(spec).snapPoints
        }
    }
}
