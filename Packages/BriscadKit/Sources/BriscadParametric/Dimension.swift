import BriscadCore
import BriscadGeometry
import Foundation

/// A linear dimension between two points, drawn offset from the measured line.
public struct DimensionSpec: Codable, Sendable, Equatable, Hashable {
    public var from: Vec3
    public var to: Vec3
    /// Offset of the dimension line from the measured points (perpendicular, in the
    /// plane given by `offsetDirection`).
    public var offset: Vec3

    public init(from: Vec3, to: Vec3, offset: Vec3 = .zero) {
        self.from = from
        self.to = to
        self.offset = offset
    }

    public var length: Double { from.distance(to: to) }
    public var lineFrom: Vec3 { from + offset }
    public var lineTo: Vec3 { to + offset }
    public var midpoint: Vec3 { (lineFrom + lineTo) * 0.5 }
}

public enum DimensionGenerator {
    /// Thin bars so dimensions are visible and pickable in 3D: the dimension line, two
    /// extension lines and two ticks.
    public static func mesh(_ spec: DimensionSpec, barSize: Double = 8) -> TriMesh {
        var mesh = TriMesh()
        func bar(_ a: Vec3, _ b: Vec3) {
            let d = b - a
            guard !d.isZeroLength else { return }
            let n = d.normalized
            let u = n.anyPerpendicular * (barSize / 2), v = n.cross(u).normalized * (barSize / 2)
            let plane = Plane(origin: a, normal: n)
            let ring = [a + u + v, a - u + v, a - u - v, a + u - v].map { plane.to2D($0) }
            mesh.append(TriMesh.extrude(Polygon2(outer: ring).normalized(), on: plane, height: d.length))
        }
        bar(spec.lineFrom, spec.lineTo)
        bar(spec.from, spec.lineFrom)
        bar(spec.to, spec.lineTo)
        let dir = (spec.lineTo - spec.lineFrom)
        if !dir.isZeroLength {
            let tick = (spec.offset.isZeroLength ? dir.normalized.anyPerpendicular : spec.offset.normalized) * 60
            bar(spec.lineFrom - tick * 0.5, spec.lineFrom + tick * 0.5)
            bar(spec.lineTo - tick * 0.5, spec.lineTo + tick * 0.5)
        }
        return mesh
    }

    public static func snapPoints(_ spec: DimensionSpec) -> [Vec3] { [spec.from, spec.to, spec.lineFrom, spec.lineTo] }
}
