import BriscadCore
import Foundation
import simd

public struct Segment: Sendable, Equatable {
    public var a: Vec3
    public var b: Vec3

    public init(_ a: Vec3, _ b: Vec3) {
        self.a = a
        self.b = b
    }

    public var direction: Vec3 { b - a }
    public var length: Double { direction.length }
    public var midpoint: Vec3 { (a + b) * 0.5 }

    public func point(at t: Double) -> Vec3 { a + direction * t }

    /// Parameter of the closest point on the infinite line to `p` (0 at `a`, 1 at `b`).
    public func lineParameter(of p: Vec3) -> Double {
        let d = direction
        let l2 = d.lengthSquared
        guard l2 > 0 else { return 0 }
        return (p - a).dot(d) / l2
    }

    public func closestPoint(to p: Vec3) -> (point: Vec3, t: Double) {
        let t = min(1, max(0, lineParameter(of: p)))
        return (point(at: t), t)
    }

    public func distance(to p: Vec3) -> Double { closestPoint(to: p).point.distance(to: p) }

    /// Closest points between two segments (Ericson, Real-Time Collision Detection 5.1.9).
    public func closestPoints(to other: Segment) -> (s: Double, t: Double, distance: Double) {
        let d1 = direction, d2 = other.direction, r = a - other.a
        let a1 = d1.lengthSquared, e = d2.lengthSquared, f = d2.dot(r)
        var s = 0.0, t = 0.0
        if a1 <= 1e-18 && e <= 1e-18 {
            return (0, 0, a.distance(to: other.a))
        }
        if a1 <= 1e-18 {
            t = min(1, max(0, f / e))
        } else {
            let c = d1.dot(r)
            if e <= 1e-18 {
                s = min(1, max(0, -c / a1))
            } else {
                let b1 = d1.dot(d2)
                let denom = a1 * e - b1 * b1
                s = denom != 0 ? min(1, max(0, (b1 * f - c * e) / denom)) : 0
                t = (b1 * s + f) / e
                if t < 0 {
                    t = 0
                    s = min(1, max(0, -c / a1))
                } else if t > 1 {
                    t = 1
                    s = min(1, max(0, (b1 - c) / a1))
                }
            }
        }
        return (s, t, point(at: s).distance(to: other.point(at: t)))
    }

    /// Closest parameter on this segment's infinite line to a ray, and the ray parameter.
    public func closestParameters(toLine ray: Ray) -> (s: Double, t: Double)? {
        let d1 = direction, d2 = ray.direction, r = a - ray.origin
        let a1 = d1.lengthSquared, b1 = d1.dot(d2), e = d2.lengthSquared
        let c = d1.dot(r), f = d2.dot(r)
        let denom = a1 * e - b1 * b1
        guard abs(denom) > 1e-12 else { return nil }
        let s = (b1 * f - c * e) / denom
        let t = (a1 * f - b1 * c) / denom
        return (s, t)
    }
}
