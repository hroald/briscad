import BriscadCore
import simd

/// Affine transform (rotation, translation, scale). Stored as a 4×4 double matrix.
public struct Transform: Sendable, Equatable {
    public var matrix: simd_double4x4

    public init(_ matrix: simd_double4x4) { self.matrix = matrix }

    public static let identity = Transform(matrix_identity_double4x4)

    public static func translation(_ t: Vec3) -> Transform {
        var m = matrix_identity_double4x4
        m.columns.3 = Vec4(t.x, t.y, t.z, 1)
        return Transform(m)
    }

    public static func scale(_ s: Vec3) -> Transform {
        Transform(simd_double4x4(diagonal: Vec4(s.x, s.y, s.z, 1)))
    }

    public static func scale(_ s: Double) -> Transform { scale(Vec3(repeating: s)) }

    /// Rotation by `angle` radians about `axis` through the origin.
    public static func rotation(angle: Double, axis: Vec3) -> Transform {
        let q = simd_quatd(angle: angle, axis: axis.normalized)
        return Transform(simd_double4x4(q))
    }

    public static func rotation(angle: Double, axis: Vec3, about center: Vec3) -> Transform {
        translation(center) * rotation(angle: angle, axis: axis) * translation(-center)
    }

    public var translation: Vec3 {
        get { Vec3(matrix.columns.3.x, matrix.columns.3.y, matrix.columns.3.z) }
        set { matrix.columns.3 = Vec4(newValue.x, newValue.y, newValue.z, 1) }
    }

    public var inverse: Transform { Transform(matrix.inverse) }

    /// Composition: `(a * b)` applies `b` first, then `a`.
    public static func * (a: Transform, b: Transform) -> Transform { Transform(a.matrix * b.matrix) }

    public func apply(toPoint p: Vec3) -> Vec3 {
        let r = matrix * Vec4(p.x, p.y, p.z, 1)
        return Vec3(r.x, r.y, r.z) / r.w
    }

    public func apply(toVector v: Vec3) -> Vec3 {
        let r = matrix * Vec4(v.x, v.y, v.z, 0)
        return Vec3(r.x, r.y, r.z)
    }

    /// Normals transform by the inverse transpose.
    public func apply(toNormal n: Vec3) -> Vec3 {
        let it = matrix.inverse.transpose
        let r = it * Vec4(n.x, n.y, n.z, 0)
        return Vec3(r.x, r.y, r.z).normalized
    }

    public func apply(to ray: Ray) -> Ray {
        Ray(origin: apply(toPoint: ray.origin), direction: apply(toVector: ray.direction))
    }

    public var float: simd_float4x4 {
        simd_float4x4(columns: (
            SIMD4<Float>(matrix.columns.0),
            SIMD4<Float>(matrix.columns.1),
            SIMD4<Float>(matrix.columns.2),
            SIMD4<Float>(matrix.columns.3)
        ))
    }
}

extension Transform: Codable {
    public init(from decoder: Decoder) throws {
        var c = try decoder.unkeyedContainer()
        var values: [Double] = []
        values.reserveCapacity(16)
        while !c.isAtEnd { values.append(try c.decode(Double.self)) }
        guard values.count == 16 else {
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "Transform needs 16 values")
        }
        let cols = (0..<4).map { i in Vec4(values[i * 4], values[i * 4 + 1], values[i * 4 + 2], values[i * 4 + 3]) }
        matrix = simd_double4x4(columns: (cols[0], cols[1], cols[2], cols[3]))
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.unkeyedContainer()
        for col in [matrix.columns.0, matrix.columns.1, matrix.columns.2, matrix.columns.3] {
            for i in 0..<4 { try c.encode(col[i]) }
        }
    }
}
