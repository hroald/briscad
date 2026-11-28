import BriscadCore
import Foundation

/// Flat triangle mesh for rendering, picking, booleans and export.
/// Positions are in the mesh's local space, millimetres.
public struct TriMesh: Sendable, Equatable, Codable {
    public var positions: [Vec3]
    public var normals: [Vec3]
    public var indices: [UInt32]
    /// Material slot per triangle (which part of the object it belongs to); empty means
    /// every triangle is in slot 0.
    public var slots: [UInt8]
    /// Physical pieces the mesh is made of (a slat, a tread), each a run of consecutive
    /// triangles with its cut size: for picking one piece and for cut lists.
    public var parts: [MeshPart] = []
    /// Texture coordinates per vertex (imported models); empty when the mesh is textured by
    /// projection. Origin at the image's bottom-left.
    public var uvs: [Vec2] = []

    public init(positions: [Vec3] = [], normals: [Vec3] = [], indices: [UInt32] = [], slots: [UInt8] = []) {
        self.positions = positions
        self.normals = normals
        self.indices = indices
        self.slots = slots
    }

    private enum CodingKeys: String, CodingKey { case positions, normals, indices, slots, parts, uvs, packed, blob }

    /// Large meshes (imported models) are stored as packed little-endian Float32/UInt32
    /// arrays: positions, normals, uvs, indices.
    static let packThreshold = 4000
    struct Packed: Codable {
        var positions: Data, normals: Data, uvs: Data?, indices: Data
    }
    static func pack(_ v: [Double]) -> Data { var f = v.map { Float($0) }; return Data(bytes: &f, count: f.count * 4) }
    static func unpack(_ d: Data) -> [Double] {
        d.withUnsafeBytes { raw in raw.bindMemory(to: Float.self).map { Double($0) } }
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        slots = []
        if let name = try c.decodeIfPresent(String.self, forKey: .blob) {
            guard let store = decoder.userInfo[MeshBlobStore.key] as? MeshBlobStore, let data = store.blobs[name],
                  let g = MeshBlobStore.deserialize(data) else {
                throw DecodingError.dataCorruptedError(forKey: .blob, in: c, debugDescription: "missing mesh file \(name)")
            }
            positions = g.positions; normals = g.normals; uvs = g.uvs; indices = g.indices
            if !g.slots.isEmpty { slots = g.slots }
        } else if let p = try c.decodeIfPresent(Packed.self, forKey: .packed) {
            func v3(_ d: Data) -> [Vec3] { let f = TriMesh.unpack(d); return stride(from: 0, to: f.count - 2, by: 3).map { Vec3(f[$0], f[$0 + 1], f[$0 + 2]) } }
            positions = v3(p.positions)
            normals = v3(p.normals)
            if let u = p.uvs { let f = TriMesh.unpack(u); uvs = stride(from: 0, to: f.count - 1, by: 2).map { Vec2(f[$0], f[$0 + 1]) } }
            indices = p.indices.withUnsafeBytes { Array($0.bindMemory(to: UInt32.self)) }
        } else {
            positions = try c.decode([Vec3].self, forKey: .positions)
            normals = try c.decode([Vec3].self, forKey: .normals)
            indices = try c.decode([UInt32].self, forKey: .indices)
            uvs = try c.decodeIfPresent([Vec2].self, forKey: .uvs) ?? []
        }
        if let sl = try c.decodeIfPresent([UInt8].self, forKey: .slots) { slots = sl }
        parts = try c.decodeIfPresent([MeshPart].self, forKey: .parts) ?? []
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        if positions.count >= TriMesh.packThreshold, let store = encoder.userInfo[MeshBlobStore.key] as? MeshBlobStore {
            try c.encode(store.put(self), forKey: .blob)
            if !parts.isEmpty { try c.encode(parts, forKey: .parts) }
            return
        } else if positions.count >= TriMesh.packThreshold {
            var idx = indices
            let p = Packed(positions: TriMesh.pack(positions.flatMap { [$0.x, $0.y, $0.z] }), normals: TriMesh.pack(normals.flatMap { [$0.x, $0.y, $0.z] }),
                           uvs: uvs.isEmpty ? nil : TriMesh.pack(uvs.flatMap { [$0.x, $0.y] }), indices: Data(bytes: &idx, count: idx.count * 4))
            try c.encode(p, forKey: .packed)
        } else {
            try c.encode(positions, forKey: .positions)
            try c.encode(normals, forKey: .normals)
            try c.encode(indices, forKey: .indices)
            if !uvs.isEmpty { try c.encode(uvs, forKey: .uvs) }
        }
        if !slots.isEmpty { try c.encode(slots, forKey: .slots) }
        if !parts.isEmpty { try c.encode(parts, forKey: .parts) }
    }

    /// Appends `piece` as one named physical part with its cut size.
    public mutating func appendPart(_ piece: TriMesh, name: String, length: Double, width: Double, thickness: Double,
                                    chamfer: Double = 0, material: String = "", note: String = "") {
        let first = triangleCount
        append(piece)
        parts.append(MeshPart(name: name, firstTriangle: first, triangleCount: triangleCount - first,
                              length: length, width: width, thickness: thickness, chamfer: chamfer, material: material, note: note))
    }

    /// Normals from the triangles, averaged at shared vertices (for meshes that come without).
    public mutating func computeFlatNormals() {
        var acc = Array(repeating: Vec3.zero, count: positions.count)
        var i = 0
        while i + 2 < indices.count {
            let a = Int(indices[i]), b = Int(indices[i + 1]), c = Int(indices[i + 2])
            let n = (positions[b] - positions[a]).cross(positions[c] - positions[a])
            acc[a] = acc[a] + n; acc[b] = acc[b] + n; acc[c] = acc[c] + n
            i += 3
        }
        normals = acc.map { $0.isZeroLength ? Vec3.unitZ : $0.normalized }
    }

    /// Index into `parts` of the piece a triangle belongs to.
    public func part(ofTriangle t: Int) -> Int? {
        parts.firstIndex { t >= $0.firstTriangle && t < $0.firstTriangle + $0.triangleCount }
    }

    /// The triangles of one part, as their own mesh (for highlighting).
    public func partMesh(_ index: Int) -> TriMesh {
        guard parts.indices.contains(index) else { return TriMesh() }
        let p = parts[index]
        let idx = Array(indices[(p.firstTriangle * 3)..<((p.firstTriangle + p.triangleCount) * 3)])
        return TriMesh(positions: positions, normals: normals, indices: idx)
    }

    /// Slot of a triangle (0 when none were assigned).
    public func slot(ofTriangle t: Int) -> UInt8 { t < slots.count ? slots[t] : 0 }

    /// Gives every triangle from `first` on the given slot, materialising the slot array.
    public mutating func setSlot(_ slot: UInt8, fromTriangle first: Int = 0) {
        let n = triangleCount
        if slots.count < n { slots += Array(repeating: 0, count: n - slots.count) }
        for t in first..<n { slots[t] = slot }
    }

    /// Appends `other` with all its triangles in `slot`.
    public mutating func append(_ other: TriMesh, slot: UInt8) {
        let first = triangleCount
        append(other)
        setSlot(slot, fromTriangle: first)
    }

    /// The triangles whose slot passes `keep` (positions are kept as they are).
    public func filteringSlots(_ keep: (UInt8) -> Bool) -> TriMesh {
        var out = TriMesh(positions: positions, normals: normals)
        out.uvs = uvs
        // Parts are dropped: their triangle runs no longer hold.
        for t in 0..<triangleCount where keep(slot(ofTriangle: t)) {
            out.indices += [indices[t * 3], indices[t * 3 + 1], indices[t * 3 + 2]]
            out.slots.append(slot(ofTriangle: t))
        }
        return out
    }

    /// Slots by face direction: upward faces, downward faces and the rest.
    public mutating func assignSlotsByNormal(up: UInt8, down: UInt8, side: UInt8) {
        slots = (0..<triangleCount).map { t in
            let n = normals[Int(indices[t * 3])]
            return n.z > 0.5 ? up : (n.z < -0.5 ? down : side)
        }
    }

    public var triangleCount: Int { indices.count / 3 }
    public var isEmpty: Bool { indices.isEmpty }

    public var bounds: BBox { BBox(points: positions) }

    public mutating func append(_ other: TriMesh) {
        let offset = UInt32(positions.count)
        let mine = triangleCount
        // Texture coordinates: kept when either side has them (zeros for the other).
        if !uvs.isEmpty || !other.uvs.isEmpty {
            if uvs.count < positions.count { uvs += Array(repeating: .zero, count: positions.count - uvs.count) }
            uvs += other.uvs.isEmpty ? Array(repeating: .zero, count: other.positions.count) : other.uvs
        }
        positions.append(contentsOf: other.positions)
        normals.append(contentsOf: other.normals)
        indices.append(contentsOf: other.indices.map { $0 + offset })
        parts += other.parts.map { var p = $0; p.firstTriangle += mine; return p }
        if !slots.isEmpty || !other.slots.isEmpty {
            if slots.count < mine { slots += Array(repeating: 0, count: mine - slots.count) }
            slots += other.slots
            if slots.count < triangleCount { slots += Array(repeating: 0, count: triangleCount - slots.count) }
        }
    }

    public func transformed(by t: Transform) -> TriMesh {
        var m = TriMesh(
            positions: positions.map { t.apply(toPoint: $0) },
            normals: normals.map { t.apply(toNormal: $0) },
            indices: indices,
            slots: slots
        )
        m.parts = parts
        m.uvs = uvs
        return m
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
                    // (a soft crease under ~14°, like a gently curved terrain, is not drawn)
                    if adj.normal.dot(n) < 0.97 { adj.count = -1 }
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
