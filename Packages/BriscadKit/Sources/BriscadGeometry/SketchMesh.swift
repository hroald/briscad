import BriscadCore
import Foundation
import simd

/// SketchUp-style face/edge geometry. Edges are the primary input; faces appear
/// automatically wherever coplanar edges close a loop, split when an edge is drawn
/// across them, and get holes when a loop is drawn inside them.
///
/// Positions are millimetres in the mesh's local space.
public struct SketchMesh: Sendable, Equatable {
    public struct VertexID: Hashable, Codable, Sendable, Comparable, CustomStringConvertible {
        public let raw: Int
        public init(_ raw: Int) { self.raw = raw }
        public static func < (a: VertexID, b: VertexID) -> Bool { a.raw < b.raw }
        public var description: String { "v\(raw)" }
    }
    public struct EdgeID: Hashable, Codable, Sendable, Comparable, CustomStringConvertible {
        public let raw: Int
        public init(_ raw: Int) { self.raw = raw }
        public static func < (a: EdgeID, b: EdgeID) -> Bool { a.raw < b.raw }
        public var description: String { "e\(raw)" }
    }
    public struct FaceID: Hashable, Codable, Sendable, Comparable, CustomStringConvertible {
        public let raw: Int
        public init(_ raw: Int) { self.raw = raw }
        public static func < (a: FaceID, b: FaceID) -> Bool { a.raw < b.raw }
        public var description: String { "f\(raw)" }
    }

    public struct Edge: Sendable, Equatable, Codable {
        public var a: VertexID
        public var b: VertexID
        public func other(_ v: VertexID) -> VertexID { v == a ? b : a }
        public func has(_ v: VertexID) -> Bool { v == a || v == b }
    }

    public struct Face: Sendable, Equatable, Codable {
        /// Counter-clockwise around `normal`.
        public var outer: [VertexID]
        /// Clockwise around `normal`.
        public var holes: [[VertexID]]
        public var normal: Vec3
        public var material: String?

        public var loops: [[VertexID]] { [outer] + holes }
    }

    struct Pair: Hashable {
        let lo: VertexID, hi: VertexID
        init(_ a: VertexID, _ b: VertexID) { lo = min(a, b); hi = max(a, b) }
    }

    public private(set) var vertices: [VertexID: Vec3] = [:]
    public private(set) var edges: [EdgeID: Edge] = [:]
    public private(set) var faces: [FaceID: Face] = [:]
    private var nextID = 1
    private var edgeByPair: [Pair: EdgeID] = [:]
    private var edgesAtVertex: [VertexID: Set<EdgeID>] = [:]

    public init() {}

    public var isEmpty: Bool { vertices.isEmpty }

    public var bounds: BBox { BBox(points: vertices.values) }

    // MARK: - Queries

    public func position(_ v: VertexID) -> Vec3 { vertices[v]! }

    public func edge(between a: VertexID, _ b: VertexID) -> EdgeID? { edgeByPair[Pair(a, b)] }

    public func edges(at v: VertexID) -> Set<EdgeID> { edgesAtVertex[v] ?? [] }

    public func segment(_ e: EdgeID) -> Segment {
        let ed = edges[e]!
        return Segment(vertices[ed.a]!, vertices[ed.b]!)
    }

    public func faces(using e: EdgeID) -> [FaceID] {
        guard let ed = edges[e] else { return [] }
        return faces.compactMap { id, f in
            f.loops.contains { loopContains($0, ed.a, ed.b) } ? id : nil
        }.sorted()
    }

    public func faces(at v: VertexID) -> [FaceID] {
        faces.compactMap { id, f in f.loops.contains { $0.contains(v) } ? id : nil }.sorted()
    }

    public func plane(of f: FaceID) -> Plane {
        let face = faces[f]!
        return Plane(origin: vertices[face.outer[0]]!, normal: face.normal)
    }

    /// Face polygon in the face plane's 2D basis.
    public func polygon(of f: FaceID) -> (plane: Plane, polygon: Polygon2) {
        let p = plane(of: f)
        let face = faces[f]!
        let poly = Polygon2(outer: face.outer.map { p.to2D(vertices[$0]!) },
                            holes: face.holes.map { $0.map { p.to2D(vertices[$0]!) } })
        return (p, poly)
    }

    public func area(of f: FaceID) -> Double { polygon(of: f).polygon.area }

    public func loopEdges(_ loop: [VertexID]) -> [EdgeID] {
        loop.indices.compactMap { edge(between: loop[$0], loop[($0 + 1) % loop.count]) }
    }

    public func edges(of f: FaceID) -> [EdgeID] {
        faces[f]!.loops.flatMap { loopEdges($0) }
    }

    /// Nearest face hit by a ray, with its parameter and point.
    public func pick(_ ray: Ray) -> (face: FaceID, t: Double, point: Vec3)? {
        var best: (FaceID, Double, Vec3)? = nil
        for id in faces.keys.sorted() {
            let (plane, poly) = polygon(of: id)
            guard let t = plane.intersect(ray), t > 0, best == nil || t < best!.1 else { continue }
            let p = ray.point(at: t)
            if poly.contains(plane.to2D(p)) { best = (id, t, p) }
        }
        return best.map { (face: $0.0, t: $0.1, point: $0.2) }
    }

    /// Nearest edge to a ray within `tolerance` world units at the closest approach.
    public func pickEdge(_ ray: Ray, tolerance: Double) -> (edge: EdgeID, t: Double, point: Vec3)? {
        var best: (EdgeID, Double, Vec3)? = nil
        for id in edges.keys.sorted() {
            let seg = segment(id)
            guard let (s, t) = seg.closestParameters(toLine: ray), t > 0 else { continue }
            let sc = min(1, max(0, s))
            let p = seg.point(at: sc)
            let d = ray.distance(to: p)
            if d <= tolerance, best == nil || t < best!.1 { best = (id, t, p) }
        }
        return best.map { (edge: $0.0, t: $0.1, point: $0.2) }
    }

    // MARK: - Low-level mutation

    private mutating func allocate() -> Int {
        defer { nextID += 1 }
        return nextID
    }

    private mutating func createVertex(_ p: Vec3) -> VertexID {
        let id = VertexID(allocate())
        vertices[id] = p
        edgesAtVertex[id] = []
        return id
    }

    private mutating func createEdge(_ a: VertexID, _ b: VertexID) -> EdgeID {
        precondition(a != b)
        if let e = edgeByPair[Pair(a, b)] { return e }
        let id = EdgeID(allocate())
        edges[id] = Edge(a: a, b: b)
        edgeByPair[Pair(a, b)] = id
        edgesAtVertex[a, default: []].insert(id)
        edgesAtVertex[b, default: []].insert(id)
        return id
    }

    private mutating func destroyEdge(_ e: EdgeID) {
        guard let ed = edges.removeValue(forKey: e) else { return }
        edgeByPair[Pair(ed.a, ed.b)] = nil
        edgesAtVertex[ed.a]?.remove(e)
        edgesAtVertex[ed.b]?.remove(e)
        for v in [ed.a, ed.b] where edgesAtVertex[v]?.isEmpty ?? true {
            vertices[v] = nil
            edgesAtVertex[v] = nil
        }
    }

    @discardableResult
    private mutating func createFace(outer: [VertexID], holes: [[VertexID]], normal: Vec3? = nil, material: String? = nil) -> FaceID {
        let n = normal ?? SketchMesh.newellNormal(outer.map { vertices[$0]! })
        let id = FaceID(allocate())
        faces[id] = Face(outer: outer, holes: holes, normal: n, material: material)
        return id
    }

    public static func newellNormalForTest(_ pts: [Vec3]) -> Vec3 { newellNormal(pts) }

    static func newellNormal(_ pts: [Vec3]) -> Vec3 {
        var n = Vec3.zero
        for i in pts.indices {
            let a = pts[i], b = pts[(i + 1) % pts.count]
            n.x += (a.y - b.y) * (a.z + b.z)
            n.y += (a.z - b.z) * (a.x + b.x)
            n.z += (a.x - b.x) * (a.y + b.y)
        }
        return n.isZeroLength ? .unitZ : n.normalized
    }

    private func loopContains(_ loop: [VertexID], _ a: VertexID, _ b: VertexID) -> Bool {
        for i in loop.indices {
            let x = loop[i], y = loop[(i + 1) % loop.count]
            if (x == a && y == b) || (x == b && y == a) { return true }
        }
        return false
    }

    /// Inserts `w` between `a` and `b` in every loop that has that edge.
    private mutating func splitLoops(_ a: VertexID, _ b: VertexID, inserting w: VertexID) {
        for (id, var face) in faces {
            var changed = false
            func patch(_ loop: inout [VertexID]) {
                var i = 0
                while i < loop.count {
                    let x = loop[i], y = loop[(i + 1) % loop.count]
                    if (x == a && y == b) || (x == b && y == a) {
                        loop.insert(w, at: i + 1)
                        changed = true
                        i += 2
                    } else {
                        i += 1
                    }
                }
            }
            patch(&face.outer)
            for h in face.holes.indices { patch(&face.holes[h]) }
            if changed { faces[id] = face }
        }
    }

    // MARK: - Vertices and edges

    /// Returns the vertex at `p`, merging with an existing vertex or splitting an edge
    /// that passes through `p`.
    @discardableResult
    public mutating func addVertex(_ p: Vec3) -> VertexID {
        if let v = vertex(near: p) { return v }
        for e in edges.keys.sorted() {
            let seg = segment(e)
            let (q, t) = seg.closestPoint(to: p)
            if q.distance(to: p) <= Tolerance.length, t > 0, t < 1 {
                let ed = edges[e]!
                let w = createVertex(q)
                destroyEdgeKeepingVertices(e)
                _ = createEdge(ed.a, w)
                _ = createEdge(w, ed.b)
                splitLoops(ed.a, ed.b, inserting: w)
                return w
            }
        }
        return createVertex(p)
    }

    private mutating func destroyEdgeKeepingVertices(_ e: EdgeID) {
        guard let ed = edges.removeValue(forKey: e) else { return }
        edgeByPair[Pair(ed.a, ed.b)] = nil
        edgesAtVertex[ed.a]?.remove(e)
        edgesAtVertex[ed.b]?.remove(e)
    }

    public func vertex(near p: Vec3) -> VertexID? {
        var best: (VertexID, Double)? = nil
        for (id, q) in vertices {
            let d = q.distance(to: p)
            if d <= Tolerance.length, best == nil || d < best!.1 || (d == best!.1 && id < best!.0) { best = (id, d) }
        }
        return best?.0
    }

    /// Draws a line. Splits edges it crosses, merges with vertices it passes, and
    /// updates faces. Returns the edges created or reused along the line, in order.
    @discardableResult
    public mutating func addLine(from p0: Vec3, to p1: Vec3) -> [EdgeID] {
        let v0 = addVertex(p0), v1 = addVertex(p1)
        guard v0 != v1 else { return [] }
        let a = vertices[v0]!, b = vertices[v1]!
        let seg = Segment(a, b)

        // Points along the segment where it must be split: existing vertices on it and
        // crossings with existing edges.
        var splits: [(t: Double, v: VertexID)] = []
        for (id, q) in vertices where id != v0 && id != v1 {
            let (c, t) = seg.closestPoint(to: q)
            if c.distance(to: q) <= Tolerance.length, t > 0, t < 1 { splits.append((t, id)) }
        }
        var crossings: [Vec3] = []
        for e in edges.keys.sorted() {
            let ed = edges[e]!
            if ed.has(v0) || ed.has(v1) { continue }
            let other = segment(e)
            let (s, t, d) = seg.closestPoints(to: other)
            guard d <= Tolerance.length, s > 0, s < 1, t > 0, t < 1 else { continue }
            // Skip collinear overlaps; their endpoints are handled as on-segment vertices.
            if seg.direction.isParallel(to: other.direction) { continue }
            crossings.append(seg.point(at: s))
        }
        for c in crossings {
            let w = addVertex(c)  // splits the crossed edge
            splits.append((seg.lineParameter(of: vertices[w]!), w))
        }
        splits.sort { $0.t < $1.t }
        var chain = [v0] + splits.map(\.v) + [v1]
        chain = chain.enumerated().filter { $0.offset == 0 || chain[$0.offset - 1] != $0.element }.map(\.element)

        var created: [EdgeID] = []
        var fresh: [EdgeID] = []
        for i in 0..<(chain.count - 1) {
            let x = chain[i], y = chain[i + 1]
            if let existing = edge(between: x, y) {
                created.append(existing)
            } else {
                let e = createEdge(x, y)
                created.append(e)
                fresh.append(e)
            }
        }
        for e in fresh { integrate(e) }
        return created
    }

    /// Adds many edges at once without splitting or face formation: vertices within
    /// tolerance are merged through a grid hash. For imported line work.
    public mutating func addEdges(_ segments: [(Vec3, Vec3)]) {
        var grid: [SIMD3<Int>: [VertexID]] = [:]
        let cell = Tolerance.length * 4
        func key(_ p: Vec3) -> SIMD3<Int> { SIMD3(Int((p.x / cell).rounded(.down)), Int((p.y / cell).rounded(.down)), Int((p.z / cell).rounded(.down))) }
        for (id, p) in vertices { grid[key(p), default: []].append(id) }
        func vertex(_ p: Vec3) -> VertexID {
            let k = key(p)
            for dx in -1...1 { for dy in -1...1 { for dz in -1...1 {
                for id in grid[SIMD3(k.x + dx, k.y + dy, k.z + dz)] ?? [] where vertices[id]!.isApproximately(p) { return id }
            } } }
            let id = createVertex(p)
            grid[k, default: []].append(id)
            return id
        }
        for (a, b) in segments {
            let va = vertex(a), vb = vertex(b)
            if va != vb { _ = createEdge(va, vb) }
        }
    }

    /// Draws a closed polyline. Returns the edges.
    @discardableResult
    public mutating func addPolygon(_ points: [Vec3]) -> [EdgeID] {
        guard points.count >= 2 else { return [] }
        var out: [EdgeID] = []
        for i in points.indices {
            out += addLine(from: points[i], to: points[(i + 1) % points.count])
        }
        return out
    }

    // MARK: - Face formation

    /// Updates faces after `e` was created: splits faces it crosses, creates faces for
    /// loops it closes.
    private mutating func integrate(_ e: EdgeID) {
        guard let ed = edges[e] else { return }
        let a = vertices[ed.a]!, b = vertices[ed.b]!
        let mid = (a + b) * 0.5

        var affected: [FaceID] = []
        for id in faces.keys.sorted() {
            let (plane, poly) = polygon(of: id)
            guard plane.contains(a), plane.contains(b) else { continue }
            if faces[id]!.loops.contains(where: { loopContains($0, ed.a, ed.b) }) { continue }
            let m2 = plane.to2D(mid)
            if poly.contains(m2) || onBoundary(poly, m2) { affected.append(id) }
        }
        var handledPlanes: [Plane] = []
        for f in affected where faces[f] != nil {
            handledPlanes.append(plane(of: f))
            repolygonize(face: f)
        }
        for plane in candidatePlanes(for: e) where !handledPlanes.contains(where: { samePlane($0, plane) }) {
            polygonize(plane: plane, requiring: e)
        }
    }

    private func onBoundary(_ poly: Polygon2, _ p: Vec2) -> Bool {
        for ring in [poly.outer] + poly.holes {
            for i in ring.indices {
                let s = Segment(Vec3(ring[i].x, ring[i].y, 0), Vec3(ring[(i + 1) % ring.count].x, ring[(i + 1) % ring.count].y, 0))
                if s.distance(to: Vec3(p.x, p.y, 0)) <= Tolerance.length { return true }
            }
        }
        return false
    }

    private func samePlane(_ p: Plane, _ q: Plane) -> Bool {
        p.normal.isParallel(to: q.normal) && Tolerance.isZero(p.signedDistance(to: q.origin))
    }

    /// Planes in which `e` could close a loop: through `e` and each non-collinear edge
    /// reachable from its endpoints along collinear chains.
    private func candidatePlanes(for e: EdgeID) -> [Plane] {
        let ed = edges[e]!
        let a = vertices[ed.a]!, b = vertices[ed.b]!
        let dir = b - a
        // Walk collinear chains from both ends.
        var lineVertices: Set<VertexID> = [ed.a, ed.b]
        var frontier = [ed.a, ed.b]
        var visited: Set<EdgeID> = [e]
        while let v = frontier.popLast() {
            for ne in edges(at: v) where !visited.contains(ne) {
                let other = edges[ne]!.other(v)
                let d = vertices[other]! - vertices[v]!
                if d.isParallel(to: dir) {
                    visited.insert(ne)
                    if lineVertices.insert(other).inserted { frontier.append(other) }
                }
            }
        }
        var planes: [Plane] = []
        for v in lineVertices {
            for ne in edges(at: v) where !visited.contains(ne) {
                let other = edges[ne]!.other(v)
                let d = vertices[other]! - vertices[v]!
                guard !d.isParallel(to: dir) else { continue }
                let n = dir.cross(d).normalized
                let plane = Plane(origin: a, normal: n)
                if !planes.contains(where: { samePlane($0, plane) }) { planes.append(plane) }
            }
        }
        return planes
    }

    private func edgesOn(_ plane: Plane) -> [EdgeID] {
        edges.keys.sorted().filter { id in
            let ed = edges[id]!
            return plane.contains(vertices[ed.a]!) && plane.contains(vertices[ed.b]!)
        }
    }

    private struct Polygonized {
        var ids: [VertexID]
        var faces: [PlanarGraph.Face]
        func loop(_ ring: [Int]) -> [VertexID] { ring.map { ids[$0] } }
    }

    private func polygonize(edgeIDs: [EdgeID], on plane: Plane) -> Polygonized {
        var ids: [VertexID] = []
        var index: [VertexID: Int] = [:]
        var pairs: [(Int, Int)] = []
        for e in edgeIDs {
            let ed = edges[e]!
            for v in [ed.a, ed.b] where index[v] == nil {
                index[v] = ids.count
                ids.append(v)
            }
            pairs.append((index[ed.a]!, index[ed.b]!))
        }
        let pts = ids.map { plane.to2D(vertices[$0]!) }
        return Polygonized(ids: ids, faces: PlanarGraph.polygonize(points: pts, edges: pairs))
    }

    static func canonical(_ loop: [VertexID]) -> [VertexID] {
        guard let minIndex = loop.indices.min(by: { loop[$0] < loop[$1] }) else { return loop }
        let rotated = Array(loop[minIndex...] + loop[..<minIndex])
        let reversed = [rotated[0]] + rotated.dropFirst().reversed()
        return rotated.lexicographicallyPrecedes(reversed) ? rotated : reversed
    }

    private func existingFace(withOuter loop: [VertexID], on plane: Plane) -> FaceID? {
        let key = SketchMesh.canonical(loop)
        for id in faces.keys.sorted() where samePlane(self.plane(of: id), plane) {
            if SketchMesh.canonical(faces[id]!.outer) == key { return id }
        }
        return nil
    }

    /// Re-derives the faces inside `f`'s region from the edges lying in it.
    private mutating func repolygonize(face f: FaceID) {
        let original = faces[f]!
        let (plane, poly) = polygon(of: f)
        var set = Set(edges(of: f))
        for e in edgesOn(plane) where !set.contains(e) {
            let m = plane.to2D(segment(e).midpoint)
            if poly.contains(m) || onBoundary(poly, m) { set.insert(e) }
        }
        let result = polygonize(edgeIDs: set.sorted(), on: plane)
        var keep = false
        var newFaces: [(outer: [VertexID], holes: [[VertexID]], area: Double)] = []
        let originalKey = SketchMesh.canonical(original.outer)
        for pf in result.faces {
            let outer = orient(result.loop(pf.outer), to: original.normal)
            let holes = pf.holes.map { orient(result.loop($0), to: original.normal, ccw: false) }
            if SketchMesh.canonical(outer) == originalKey {
                // Same outer loop; holes may have changed.
                if Set(holes.map(SketchMesh.canonical)) == Set(original.holes.map(SketchMesh.canonical)) {
                    keep = true
                } else {
                    newFaces.append((outer, holes, pf.area))
                }
            } else if existingFace(withOuter: outer, on: plane) == nil {
                newFaces.append((outer, holes, pf.area))
            }
        }
        if !keep { faces[f] = nil }
        // Largest new region inherits the original id so selection and materials survive.
        newFaces.sort { $0.area > $1.area }
        for (i, nf) in newFaces.enumerated() {
            if i == 0, !keep {
                faces[f] = Face(outer: nf.outer, holes: nf.holes, normal: original.normal, material: original.material)
            } else {
                createFace(outer: nf.outer, holes: nf.holes, normal: original.normal, material: original.material)
            }
        }
    }

    /// Creates faces for loops in `plane` that use `e` and do not exist yet.
    private mutating func polygonize(plane: Plane, requiring e: EdgeID) {
        let ed = edges[e]!
        let result = polygonize(edgeIDs: edgesOn(plane), on: plane)
        for pf in result.faces {
            let outer = result.loop(pf.outer)
            guard loopContains(outer, ed.a, ed.b) else { continue }
            guard existingFace(withOuter: outer, on: plane) == nil else { continue }
            let holes = pf.holes.map { orient(result.loop($0), to: plane.normal, ccw: false) }
            createFace(outer: orient(outer, to: plane.normal), holes: holes, normal: plane.normal)
        }
    }

    /// Returns the loop ordered counter-clockwise (or clockwise) around `normal`.
    private func oriented(_ loop: [VertexID], to normal: Vec3, ccw: Bool = true) -> [VertexID] {
        orient(loop, to: normal, ccw: ccw)
    }

    /// Returns the loop ordered counter-clockwise (or clockwise) around `normal`.
    private func orient(_ loop: [VertexID], to normal: Vec3, ccw: Bool = true) -> [VertexID] {
        let n = SketchMesh.newellNormal(loop.map { vertices[$0]! })
        let isCCW = n.dot(normal) > 0
        return isCCW == ccw ? loop : loop.reversed()
    }

    // MARK: - Erasing

    /// Erases an edge. Faces bounded by it are removed, except that two coplanar faces
    /// sharing it are merged into one (SketchUp behaviour).
    public mutating func eraseEdge(_ e: EdgeID) {
        guard let ed = edges[e] else { return }
        let users = faces(using: e)
        if users.count == 2 {
            let f1 = users[0], f2 = users[1]
            if faces[f1]!.normal.isParallel(to: faces[f2]!.normal), faces[f1]!.normal.dot(faces[f2]!.normal) > 0,
               sharedEdgeCount(f1, f2) == 1 {
                mergeFaces(f1, f2, across: ed)
            }
        }
        // Whatever could not be merged loses its faces.
        for f in faces(using: e) { faces[f] = nil }
        destroyEdge(e)
    }

    /// Number of edges two faces have in common (loops that share several edges cannot
    /// be joined into one simple loop by removing a single edge).
    private func sharedEdgeCount(_ a: FaceID, _ b: FaceID) -> Int {
        let ea = Set(edges(of: a))
        return edges(of: b).filter { ea.contains($0) }.count
    }

    public mutating func eraseFace(_ f: FaceID) {
        faces[f] = nil
    }

    /// Erases a vertex and all edges at it.
    public mutating func eraseVertex(_ v: VertexID) {
        for e in edges(at: v) { eraseEdge(e) }
        vertices[v] = nil
        edgesAtVertex[v] = nil
    }

    private mutating func mergeFaces(_ f1: FaceID, _ f2: FaceID, across ed: Edge) {
        let a = faces[f1]!, b = faces[f2]!
        func loopIndex(_ face: Face) -> Int? { face.loops.firstIndex { loopContains($0, ed.a, ed.b) } }
        guard let i1 = loopIndex(a), let i2 = loopIndex(b) else { return }
        let l1 = a.loops[i1], l2 = b.loops[i2]
        let merged = SketchMesh.joinLoops(l1, l2, removing: ed)
        var outer: [VertexID]
        var holes: [[VertexID]]
        if i1 == 0 && i2 == 0 {
            outer = merged
            holes = a.holes + b.holes
        } else if i1 == 0 {
            // f1's outer joins f2's hole: f1 is an island inside f2.
            outer = b.outer
            holes = b.holes.enumerated().filter { $0.offset != i2 - 1 }.map(\.element) + a.holes
            if !isDegenerate(merged) { holes.append(merged) }
        } else if i2 == 0 {
            outer = a.outer
            holes = a.holes.enumerated().filter { $0.offset != i1 - 1 }.map(\.element) + b.holes
            if !isDegenerate(merged) { holes.append(merged) }
        } else {
            return  // Both holes: unexpected topology, leave as is.
        }
        faces[f2] = nil
        faces[f1] = Face(outer: outer, holes: holes, normal: a.normal, material: a.material)
    }

    private func isDegenerate(_ loop: [VertexID]) -> Bool {
        guard loop.count >= 3 else { return true }
        let n = SketchMesh.newellNormal(loop.map { vertices[$0]! })
        var area = Vec3.zero
        let pts = loop.map { vertices[$0]! }
        for i in pts.indices { area += pts[i].cross(pts[(i + 1) % pts.count]) }
        return abs(area.dot(n)) * 0.5 <= Tolerance.lengthSquared
    }

    /// Joins two loops that share the edge (a,b) traversed in opposite directions.
    static func joinLoops(_ l1: [VertexID], _ l2: [VertexID], removing ed: Edge) -> [VertexID] {
        func rotate(_ loop: [VertexID], toStartAfter a: VertexID, _ b: VertexID) -> [VertexID] {
            for i in loop.indices {
                let x = loop[i], y = loop[(i + 1) % loop.count]
                if x == a && y == b {
                    let start = (i + 1) % loop.count
                    return Array(loop[start...] + loop[..<start])  // starts at b, ends at a
                }
            }
            return loop
        }
        // l1 contains a->b (so rotated starts at b and ends at a), l2 contains b->a.
        var first = rotate(l1, toStartAfter: ed.a, ed.b)
        var second = rotate(l2, toStartAfter: ed.b, ed.a)
        if first.first != ed.b {  // l1 had b->a instead
            first = rotate(l1, toStartAfter: ed.b, ed.a)
            second = rotate(l2, toStartAfter: ed.a, ed.b)
        }
        // first: [b ... a], second: [a ... b]  ->  [b ... a ... (b)]
        var merged = first + second.dropFirst().dropLast()
        var cleaned: [VertexID] = []
        for v in merged where cleaned.last != v { cleaned.append(v) }
        if cleaned.count > 1, cleaned.first == cleaned.last { cleaned.removeLast() }
        merged = cleaned
        return merged
    }

    // MARK: - Push/pull

    /// Push/pull a face along its normal. Returns the face at the new position.
    @discardableResult
    public mutating func pushPull(_ f: FaceID, distance: Double) -> FaceID? {
        guard let face = faces[f], abs(distance) > Tolerance.length else { return f }
        let n = face.normal
        let offset = n * distance
        let loopVertices = Set(face.loops.flatMap { $0 })

        // Move mode: every other face at the loop vertices stays planar when the loop is
        // translated along the normal (its plane contains the normal direction).
        let originalEdges = edges(of: f)
        var canMove = originalEdges.allSatisfy { faces(using: $0).count >= 2 }
        for v in loopVertices where canMove {
            for other in faces(at: v) where other != f {
                if abs(faces[other]!.normal.dot(n)) > Tolerance.angle { canMove = false; break }
            }
            if !canMove { break }
            // Edges at the vertex that are not part of any face and not parallel: would be stretched.
            for e in edges(at: v) where faces(using: e).isEmpty {
                let d = segment(e).direction
                if !d.isParallel(to: n) { canMove = false; break }
            }
            if !canMove { break }
        }
        if canMove {
            for v in loopVertices { vertices[v]! += offset }
            return f
        }

        // Extrude mode. A lone surface (some edge without another face) keeps the original
        // face as the bottom of the new solid; a face in a closed surface moves instead.
        // Pulling (or pushing a lone face) makes a prism of material; pushing a face of a
        // closed surface carves a void prism, so every normal points the other way.
        let lone = originalEdges.contains { faces(using: $0).count == 1 }
        let sign = distance > 0 ? 1.0 : -1.0
        let material = distance > 0 || lone
        var map: [VertexID: VertexID] = [:]
        for v in loopVertices.sorted() { map[v] = addVertex(vertices[v]! + offset) }
        for loop in face.loops {
            for i in loop.indices {
                let a = loop[i], b = loop[(i + 1) % loop.count]
                let a2 = map[a]!, b2 = map[b]!
                _ = createEdge(a, a2)
                _ = createEdge(b, b2)
                _ = createEdge(a2, b2)
                let outward = (vertices[b]! - vertices[a]!).cross(n).normalized
                let wanted = material ? outward : -outward
                createFace(outer: oriented([a, b, b2, a2], to: wanted), holes: [], normal: wanted, material: face.material)
            }
        }
        let topNormal = material ? n * sign : n
        let top = createFace(outer: oriented(face.outer.map { map[$0]! }, to: topNormal),
                             holes: face.holes.map { oriented($0.map { map[$0]! }, to: topNormal, ccw: false) },
                             normal: topNormal, material: face.material)
        if lone {
            let bottomNormal = -n * sign
            faces[f] = Face(outer: oriented(face.outer, to: bottomNormal),
                            holes: face.holes.map { oriented($0, to: bottomNormal, ccw: false) },
                            normal: bottomNormal, material: face.material)
        } else {
            faces[f] = nil
        }

        // Merge new side faces with coplanar neighbours across the original edges.
        for e in originalEdges {
            let users = faces(using: e)
            guard users.count == 2 else { continue }
            let n1 = faces[users[0]]!.normal, n2 = faces[users[1]]!.normal
            if n1.isParallel(to: n2), n1.dot(n2) > 0 { eraseEdge(e) }
        }
        return top
    }

    // MARK: - Moving

    /// Translates vertices. Faces that stop being planar are split into triangles.
    public mutating func moveVertices(_ ids: Set<VertexID>, by delta: Vec3) {
        for v in ids where vertices[v] != nil { vertices[v]! += delta }
        var touched: Set<FaceID> = []
        for v in ids { touched.formUnion(faces(at: v)) }
        for f in touched.sorted() {
            guard let face = faces[f] else { continue }
            let pts = face.outer.map { vertices[$0]! }
            let n = SketchMesh.newellNormal(pts)
            let plane = Plane(origin: pts[0], normal: n)
            let planar = face.loops.allSatisfy { $0.allSatisfy { plane.contains(vertices[$0]!) } }
            if planar {
                faces[f]!.normal = n
            } else {
                triangulateFace(f)
            }
        }
    }

    private mutating func triangulateFace(_ f: FaceID) {
        let face = faces[f]!
        let (plane, poly) = polygon(of: f)
        let (verts2, tris) = poly.triangulate()
        let ids = face.outer + face.holes.flatMap { $0 }
        guard verts2.count == ids.count else { return }
        faces[f] = nil
        for (a, b, c) in tris {
            let loop = [ids[a], ids[b], ids[c]]
            for i in 0..<3 { _ = createEdge(loop[i], loop[(i + 1) % 3]) }
            createFace(outer: loop, holes: [], material: face.material)
        }
        _ = plane
    }

    public func transformed(by t: Transform) -> SketchMesh {
        var m = self
        for (id, p) in vertices { m.vertices[id] = t.apply(toPoint: p) }
        for (id, f) in faces { m.faces[id]!.normal = t.apply(toNormal: f.normal) }
        return m
    }

    // MARK: - Rendering

    public struct Renderable: Sendable {
        public var mesh: TriMesh
        /// Face id per triangle.
        public var triangleFaces: [FaceID]
        public var edgeSegments: [(EdgeID, Vec3, Vec3)]
    }

    public func renderable() -> Renderable {
        var mesh = TriMesh()
        var triangleFaces: [FaceID] = []
        for id in faces.keys.sorted() {
            let (plane, poly) = polygon(of: id)
            let before = mesh.triangleCount
            mesh.addFace(poly, on: plane)
            triangleFaces += Array(repeating: id, count: mesh.triangleCount - before)
        }
        let segs = edges.keys.sorted().map { id -> (EdgeID, Vec3, Vec3) in
            let ed = edges[id]!
            return (id, vertices[ed.a]!, vertices[ed.b]!)
        }
        return Renderable(mesh: mesh, triangleFaces: triangleFaces, edgeSegments: segs)
    }

    public func triMesh() -> TriMesh { renderable().mesh }
}

// MARK: - Codable (explicit so the file format is readable: arrays of records)

extension SketchMesh: Codable {
    private struct VertexRecord: Codable { var id: Int; var p: Vec3 }
    private struct EdgeRecord: Codable { var id: Int; var a: Int; var b: Int }
    private struct FaceRecord: Codable { var id: Int; var outer: [Int]; var holes: [[Int]]; var normal: Vec3; var material: String? }
    private enum CodingKeys: String, CodingKey { case vertices, edges, faces, nextID }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        for r in try c.decode([VertexRecord].self, forKey: .vertices) {
            vertices[VertexID(r.id)] = r.p
            edgesAtVertex[VertexID(r.id)] = []
        }
        for r in try c.decode([EdgeRecord].self, forKey: .edges) {
            let id = EdgeID(r.id), a = VertexID(r.a), b = VertexID(r.b)
            edges[id] = Edge(a: a, b: b)
            edgeByPair[Pair(a, b)] = id
            edgesAtVertex[a, default: []].insert(id)
            edgesAtVertex[b, default: []].insert(id)
        }
        for r in try c.decode([FaceRecord].self, forKey: .faces) {
            faces[FaceID(r.id)] = Face(outer: r.outer.map(VertexID.init), holes: r.holes.map { $0.map(VertexID.init) },
                                       normal: r.normal, material: r.material)
        }
        nextID = try c.decode(Int.self, forKey: .nextID)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(vertices.keys.sorted().map { VertexRecord(id: $0.raw, p: vertices[$0]!) }, forKey: .vertices)
        try c.encode(edges.keys.sorted().map { EdgeRecord(id: $0.raw, a: edges[$0]!.a.raw, b: edges[$0]!.b.raw) }, forKey: .edges)
        try c.encode(faces.keys.sorted().map { id -> FaceRecord in
            let f = faces[id]!
            return FaceRecord(id: id.raw, outer: f.outer.map(\.raw), holes: f.holes.map { $0.map(\.raw) }, normal: f.normal, material: f.material)
        }, forKey: .faces)
        try c.encode(nextID, forKey: .nextID)
    }
}
