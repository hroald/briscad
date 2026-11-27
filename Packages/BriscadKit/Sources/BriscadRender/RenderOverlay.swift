import BriscadCore
import BriscadGeometry
import BriscadModel
import simd

/// Transient drawing on top of the model: tool feedback, highlights, previews.
/// Rebuilt by the active tool; the renderer uploads it when `version` changes.
public struct RenderOverlay: Sendable {
    public struct Line: Sendable {
        public var a: Vec3
        public var b: Vec3
        public var color: SIMD4<Float>
        public var width: Float
        public var depthTested: Bool
        public init(_ a: Vec3, _ b: Vec3, color: SIMD4<Float>, width: Float = 2, depthTested: Bool = false) {
            self.a = a; self.b = b; self.color = color; self.width = width; self.depthTested = depthTested
        }
    }

    public struct Point: Sendable {
        public var position: Vec3
        public var color: SIMD4<Float>
        public var size: Float
        public init(_ position: Vec3, color: SIMD4<Float>, size: Float = 9) {
            self.position = position; self.color = color; self.size = size
        }
    }

    public struct FaceHighlight: Sendable {
        public var entity: EntityID
        public var face: SketchMesh.FaceID
        public var color: SIMD4<Float>
        public init(entity: EntityID, face: SketchMesh.FaceID, color: SIMD4<Float>) {
            self.entity = entity; self.face = face; self.color = color
        }
    }

    public struct EdgeHighlight: Sendable {
        public var entity: EntityID
        public var edge: SketchMesh.EdgeID
        public var color: SIMD4<Float>
        public var width: Float
        public init(entity: EntityID, edge: SketchMesh.EdgeID, color: SIMD4<Float>, width: Float = 3) {
            self.entity = entity; self.edge = edge; self.color = color; self.width = width
        }
    }

    /// Replaces an entity's drawing while a tool previews a change.
    public struct Preview: Sendable {
        public var mesh: TriMesh
        public var edges: [(Vec3, Vec3)]
        public init(mesh: TriMesh, edges: [(Vec3, Vec3)]) {
            self.mesh = mesh; self.edges = edges
        }
    }

    public var lines: [Line] = []
    public var points: [Point] = []
    public var faceHighlights: [FaceHighlight] = []
    public var edgeHighlights: [EdgeHighlight] = []
    /// Local-space preview geometry per entity.
    public var previews: [EntityID: Preview] = [:]
    /// Screen-space rubber-band rectangle (points, origin bottom-left).
    public var screenRect: (Vec2, Vec2)?
    public var version: Int = 0

    public init() {}

    public var isEmpty: Bool {
        lines.isEmpty && points.isEmpty && faceHighlights.isEmpty && edgeHighlights.isEmpty && previews.isEmpty && screenRect == nil
    }
}
