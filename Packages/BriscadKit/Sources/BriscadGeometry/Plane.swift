import BriscadCore

public struct Plane: Sendable, Equatable, Codable {
    public var origin: Vec3
    public var normal: Vec3  // unit length

    public init(origin: Vec3, normal: Vec3) {
        self.origin = origin
        self.normal = normal.normalized
    }

    public static let xy = Plane(origin: .zero, normal: .unitZ)
    public static let xz = Plane(origin: .zero, normal: .unitY)
    public static let yz = Plane(origin: .zero, normal: .unitX)

    /// Plane through three points, normal by right-hand rule. Nil if degenerate.
    public init?(_ a: Vec3, _ b: Vec3, _ c: Vec3) {
        let n = (b - a).cross(c - a)
        guard !n.isZeroLength else { return nil }
        self.init(origin: a, normal: n)
    }

    /// Positive on the side the normal points to.
    @inlinable public func signedDistance(to p: Vec3) -> Double { (p - origin).dot(normal) }

    public func contains(_ p: Vec3) -> Bool { Tolerance.isZero(signedDistance(to: p)) }

    public func project(_ p: Vec3) -> Vec3 { p - normal * signedDistance(to: p) }

    /// Ray parameter where the ray hits the plane. Nil if parallel.
    public func intersect(_ ray: Ray) -> Double? {
        let denom = normal.dot(ray.direction)
        guard abs(denom) > Tolerance.angle else { return nil }
        return (origin - ray.origin).dot(normal) / denom
    }

    /// An orthonormal basis (u, v) in the plane such that u × v = normal.
    /// Prefers world X as u (then world Y) so the XY plane maps 2D (x, y) to world (x, y).
    public var basis: (u: Vec3, v: Vec3) {
        var u = Vec3.unitX - normal * normal.dot(.unitX)
        if u.lengthSquared < 1e-12 { u = Vec3.unitY - normal * normal.dot(.unitY) }
        u = u.normalized
        let v = normal.cross(u).normalized
        return (u, v)
    }

    /// Maps a 3D point in the plane to 2D plane coordinates.
    public func to2D(_ p: Vec3) -> Vec2 {
        let (u, v) = basis
        let d = p - origin
        return Vec2(d.dot(u), d.dot(v))
    }

    public func to3D(_ p: Vec2) -> Vec3 {
        let (u, v) = basis
        return origin + u * p.x + v * p.y
    }
}
