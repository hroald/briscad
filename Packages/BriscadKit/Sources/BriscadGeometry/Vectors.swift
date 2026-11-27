import BriscadCore
import simd

public typealias Vec2 = SIMD2<Double>
public typealias Vec3 = SIMD3<Double>
public typealias Vec4 = SIMD4<Double>

extension SIMD3 where Scalar == Double {
    public static let zero = Vec3(0, 0, 0)
    public static let unitX = Vec3(1, 0, 0)
    public static let unitY = Vec3(0, 1, 0)
    public static let unitZ = Vec3(0, 0, 1)

    @inlinable public var length: Double { simd.length(self) }
    @inlinable public var lengthSquared: Double { simd.length_squared(self) }
    @inlinable public var normalized: Vec3 { simd.normalize(self) }

    @inlinable public func dot(_ other: Vec3) -> Double { simd.dot(self, other) }
    @inlinable public func cross(_ other: Vec3) -> Vec3 { simd.cross(self, other) }
    @inlinable public func distance(to other: Vec3) -> Double { simd.distance(self, other) }

    /// True when the two points are within the length tolerance of each other.
    @inlinable public func isApproximately(_ other: Vec3) -> Bool {
        simd.distance_squared(self, other) <= Tolerance.lengthSquared
    }

    /// True when the direction is parallel (or anti-parallel) to `other`.
    public func isParallel(to other: Vec3) -> Bool {
        let c = cross(other).length
        return c <= Tolerance.angle * length * other.length
    }

    public var isZeroLength: Bool { lengthSquared <= Tolerance.lengthSquared }

    /// Any unit vector perpendicular to this one.
    public var anyPerpendicular: Vec3 {
        let axis = abs(x) < 0.9 ? Vec3.unitX : Vec3.unitY
        return cross(axis).normalized
    }

    public var xy: Vec2 { Vec2(x, y) }
    public var float: SIMD3<Float> { SIMD3<Float>(Float(x), Float(y), Float(z)) }
}

extension SIMD2 where Scalar == Double {
    public static let zero = Vec2(0, 0)

    @inlinable public var length: Double { simd.length(self) }
    @inlinable public var lengthSquared: Double { simd.length_squared(self) }
    @inlinable public var normalized: Vec2 { simd.normalize(self) }
    @inlinable public func dot(_ other: Vec2) -> Double { simd.dot(self, other) }
    /// 2D cross product (z component of the 3D cross).
    @inlinable public func cross(_ other: Vec2) -> Double { x * other.y - y * other.x }
    @inlinable public func distance(to other: Vec2) -> Double { simd.distance(self, other) }
    @inlinable public func isApproximately(_ other: Vec2) -> Bool {
        simd.distance_squared(self, other) <= Tolerance.lengthSquared
    }
    /// Rotated 90° counter-clockwise.
    public var perpendicular: Vec2 { Vec2(-y, x) }
}
