import BriscadCore
import Foundation
import simd

public struct BBox: Sendable, Equatable, Codable {
    public var min: Vec3
    public var max: Vec3

    public init(min: Vec3, max: Vec3) {
        self.min = min
        self.max = max
    }

    public static let empty = BBox(min: Vec3(repeating: .infinity), max: Vec3(repeating: -.infinity))

    public init(points: some Sequence<Vec3>) {
        self = .empty
        for p in points { expand(p) }
    }

    public var isEmpty: Bool { min.x > max.x }
    public var center: Vec3 { (min + max) * 0.5 }
    public var size: Vec3 { isEmpty ? .zero : max - min }
    public var diagonal: Double { size.length }

    public mutating func expand(_ p: Vec3) {
        min = simd_min(min, p)
        max = simd_max(max, p)
    }

    public mutating func expand(_ other: BBox) {
        guard !other.isEmpty else { return }
        expand(other.min)
        expand(other.max)
    }

    public func union(_ other: BBox) -> BBox {
        var b = self
        b.expand(other)
        return b
    }

    public func contains(_ p: Vec3) -> Bool {
        p.x >= min.x - Tolerance.length && p.x <= max.x + Tolerance.length &&
        p.y >= min.y - Tolerance.length && p.y <= max.y + Tolerance.length &&
        p.z >= min.z - Tolerance.length && p.z <= max.z + Tolerance.length
    }

    public func transformed(by t: Transform) -> BBox {
        guard !isEmpty else { return self }
        var corners: [Vec3] = []
        for x in [min.x, max.x] { for y in [min.y, max.y] { for z in [min.z, max.z] {
            corners.append(t.apply(toPoint: Vec3(x, y, z)))
        } } }
        return BBox(points: corners)
    }

    /// Slab test. Returns the entry parameter or nil if the ray misses.
    public func intersect(_ ray: Ray) -> Double? {
        guard !isEmpty else { return nil }
        var tmin = -Double.infinity
        var tmax = Double.infinity
        for i in 0..<3 {
            let o = ray.origin[i], d = ray.direction[i]
            if abs(d) < 1e-12 {
                if o < min[i] || o > max[i] { return nil }
            } else {
                var t1 = (min[i] - o) / d
                var t2 = (max[i] - o) / d
                if t1 > t2 { swap(&t1, &t2) }
                tmin = Swift.max(tmin, t1)
                tmax = Swift.min(tmax, t2)
                if tmin > tmax { return nil }
            }
        }
        return tmax < 0 ? nil : Swift.max(tmin, 0)
    }
}
