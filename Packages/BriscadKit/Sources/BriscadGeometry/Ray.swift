import BriscadCore

public struct Ray: Sendable, Equatable {
    public var origin: Vec3
    public var direction: Vec3  // unit length

    public init(origin: Vec3, direction: Vec3) {
        self.origin = origin
        self.direction = direction.normalized
    }

    @inlinable public func point(at t: Double) -> Vec3 { origin + direction * t }

    /// Parameter of the point on the ray closest to `p`.
    public func closestParameter(to p: Vec3) -> Double { (p - origin).dot(direction) }

    public func distance(to p: Vec3) -> Double {
        let t = max(0, closestParameter(to: p))
        return point(at: t).distance(to: p)
    }
}
