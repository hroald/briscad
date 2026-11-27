import BriscadCore

/// Flat triangle mesh for rendering, picking, booleans and export.
/// Positions are in the mesh's local space, millimetres.
public struct TriMesh: Sendable, Equatable, Codable {
    public var positions: [Vec3]
    public var normals: [Vec3]
    public var indices: [UInt32]

    public init(positions: [Vec3] = [], normals: [Vec3] = [], indices: [UInt32] = []) {
        self.positions = positions
        self.normals = normals
        self.indices = indices
    }

    public var triangleCount: Int { indices.count / 3 }
    public var isEmpty: Bool { indices.isEmpty }

    public var bounds: BBox { BBox(points: positions) }

    public mutating func append(_ other: TriMesh) {
        let offset = UInt32(positions.count)
        positions.append(contentsOf: other.positions)
        normals.append(contentsOf: other.normals)
        indices.append(contentsOf: other.indices.map { $0 + offset })
    }

    public func transformed(by t: Transform) -> TriMesh {
        TriMesh(
            positions: positions.map { t.apply(toPoint: $0) },
            normals: normals.map { t.apply(toNormal: $0) },
            indices: indices
        )
    }

    /// Adds a planar face with flat normals (positions duplicated per face, so edges stay sharp).
    public mutating func addFace(_ polygon: Polygon2, on plane: Plane, flip: Bool = false) {
        let (verts2, tris) = polygon.triangulate()
        let base = UInt32(positions.count)
        let n = flip ? -plane.normal : plane.normal
        for v in verts2 {
            positions.append(plane.to3D(v))
            normals.append(n)
        }
        for (a, b, c) in tris {
            if flip {
                indices += [base + UInt32(a), base + UInt32(c), base + UInt32(b)]
            } else {
                indices += [base + UInt32(a), base + UInt32(b), base + UInt32(c)]
            }
        }
    }

    /// Axis-aligned box with its min corner at `origin`.
    public static func box(origin: Vec3 = .zero, size: Vec3) -> TriMesh {
        var m = TriMesh()
        let lo = origin, hi = origin + size
        // Each face: four corners CCW seen from outside, plus outward normal.
        let faces: [([Vec3], Vec3)] = [
            ([Vec3(lo.x, lo.y, lo.z), Vec3(lo.x, hi.y, lo.z), Vec3(hi.x, hi.y, lo.z), Vec3(hi.x, lo.y, lo.z)], -Vec3.unitZ),
            ([Vec3(lo.x, lo.y, hi.z), Vec3(hi.x, lo.y, hi.z), Vec3(hi.x, hi.y, hi.z), Vec3(lo.x, hi.y, hi.z)], Vec3.unitZ),
            ([Vec3(lo.x, lo.y, lo.z), Vec3(hi.x, lo.y, lo.z), Vec3(hi.x, lo.y, hi.z), Vec3(lo.x, lo.y, hi.z)], -Vec3.unitY),
            ([Vec3(lo.x, hi.y, lo.z), Vec3(lo.x, hi.y, hi.z), Vec3(hi.x, hi.y, hi.z), Vec3(hi.x, hi.y, lo.z)], Vec3.unitY),
            ([Vec3(lo.x, lo.y, lo.z), Vec3(lo.x, lo.y, hi.z), Vec3(lo.x, hi.y, hi.z), Vec3(lo.x, hi.y, lo.z)], -Vec3.unitX),
            ([Vec3(hi.x, lo.y, lo.z), Vec3(hi.x, hi.y, lo.z), Vec3(hi.x, hi.y, hi.z), Vec3(hi.x, lo.y, hi.z)], Vec3.unitX),
        ]
        for (corners, n) in faces {
            let base = UInt32(m.positions.count)
            m.positions += corners
            m.normals += Array(repeating: n, count: 4)
            m.indices += [base, base + 1, base + 2, base, base + 2, base + 3]
        }
        return m
    }

    /// Extrudes a polygon lying on `plane` by `height` along the plane normal.
    public static func extrude(_ polygon: Polygon2, on plane: Plane, height: Double) -> TriMesh {
        let poly = polygon.normalized()
        var m = TriMesh()
        let top = Plane(origin: plane.origin + plane.normal * height, normal: plane.normal)
        m.addFace(poly, on: plane, flip: height > 0)
        m.addFace(poly, on: top, flip: height < 0)
        func sides(_ ring: [Vec2], outward: Bool) {
            for i in ring.indices {
                let a2 = ring[i], b2 = ring[(i + 1) % ring.count]
                let a = plane.to3D(a2), b = plane.to3D(b2)
                let c = b + plane.normal * height, d = a + plane.normal * height
                var n = (b - a).cross(plane.normal).normalized
                if height < 0 { n = -n }
                if !outward { n = -n }
                let base = UInt32(m.positions.count)
                m.positions += [a, b, c, d]
                m.normals += Array(repeating: n, count: 4)
                if (height > 0) == outward {
                    m.indices += [base, base + 1, base + 2, base, base + 2, base + 3]
                } else {
                    m.indices += [base, base + 2, base + 1, base, base + 3, base + 2]
                }
            }
        }
        sides(poly.outer, outward: true)
        for hole in poly.holes { sides(hole, outward: false) }
        return m
    }

    /// Möller–Trumbore. Returns the nearest hit parameter and triangle index.
    public func intersect(_ ray: Ray) -> (t: Double, triangle: Int)? {
        var best: (Double, Int)? = nil
        var i = 0
        while i + 2 < indices.count {
            let a = positions[Int(indices[i])]
            let b = positions[Int(indices[i + 1])]
            let c = positions[Int(indices[i + 2])]
            if let t = TriMesh.intersect(ray, a, b, c), t >= 0, best == nil || t < best!.0 {
                best = (t, i / 3)
            }
            i += 3
        }
        return best.map { (t: $0.0, triangle: $0.1) }
    }

    static func intersect(_ ray: Ray, _ a: Vec3, _ b: Vec3, _ c: Vec3) -> Double? {
        let e1 = b - a, e2 = c - a
        let p = ray.direction.cross(e2)
        let det = e1.dot(p)
        if abs(det) < 1e-12 { return nil }
        let inv = 1 / det
        let s = ray.origin - a
        let u = s.dot(p) * inv
        if u < 0 || u > 1 { return nil }
        let q = s.cross(e1)
        let v = ray.direction.dot(q) * inv
        if v < 0 || u + v > 1 { return nil }
        return e2.dot(q) * inv
    }

    /// Edges worth drawing: boundary edges and edges between non-coplanar triangles.
    /// Triangulation diagonals inside a flat face are skipped.
    public var featureEdges: [(UInt32, UInt32)] {
        struct Adjacent { var normal: Vec3; var count: Int }
        var byEdge: [UInt64: Adjacent] = [:]
        var order: [UInt64] = []
        var i = 0
        while i + 2 < indices.count {
            let a = positions[Int(indices[i])], b = positions[Int(indices[i + 1])], c = positions[Int(indices[i + 2])]
            let n = (b - a).cross(c - a).normalized
            for (x, y) in [(indices[i], indices[i + 1]), (indices[i + 1], indices[i + 2]), (indices[i + 2], indices[i])] {
                let lo = min(x, y), hi = max(x, y)
                let key = UInt64(lo) << 32 | UInt64(hi)
                if var adj = byEdge[key] {
                    adj.count += 1
                    // Mark as feature if the normals differ; keep the first normal otherwise.
                    if !adj.normal.isParallel(to: n) || adj.normal.dot(n) < 0 { adj.count = -1 }
                    byEdge[key] = adj
                } else {
                    byEdge[key] = Adjacent(normal: n, count: 1)
                    order.append(key)
                }
            }
            i += 3
        }
        var out: [(UInt32, UInt32)] = []
        for key in order {
            guard let adj = byEdge[key], adj.count == 1 || adj.count < 0 else { continue }
            out.append((UInt32(key >> 32), UInt32(key & 0xFFFF_FFFF)))
        }
        return out
    }
}
