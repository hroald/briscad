import BriscadCore
import BriscadGeometry
import Foundation

/// A constraint-driven 2D sketch on a level plane (Fusion 360 style): points and lines
/// with geometric and dimensional constraints solved by `SketchSolver`. Walls can be
/// generated from its connected chains and follow the sketch when it changes.
public struct Sketch2D: Codable, Sendable, Equatable, Hashable {
    public struct Point: Codable, Sendable, Equatable, Hashable, Identifiable {
        public var id: UUID
        public var position: Vec2
        public var fixed: Bool
        public init(id: UUID = UUID(), position: Vec2, fixed: Bool = false) {
            self.id = id
            self.position = position
            self.fixed = fixed
        }
    }

    public struct Line: Codable, Sendable, Equatable, Hashable, Identifiable {
        public var id: UUID
        public var a: UUID
        public var b: UUID
        public init(id: UUID = UUID(), a: UUID, b: UUID) {
            self.id = id
            self.a = a
            self.b = b
        }
    }

    public enum Constraint: Codable, Sendable, Equatable, Hashable {
        case horizontal(line: UUID)
        case vertical(line: UUID)
        case length(line: UUID, value: Double)
        case distance(from: UUID, to: UUID, value: Double)
        case parallel(UUID, UUID)
        case perpendicular(UUID, UUID)
        /// Angle from the first line's direction to the second, degrees.
        case angle(UUID, UUID, degrees: Double)
        case equalLength(UUID, UUID)
        /// The point lies on the infinite line through the given sketch line.
        case pointOnLine(point: UUID, line: UUID)

        public var title: String {
            switch self {
            case .pointOnLine: "Punkt på linje"
            case .horizontal: "Horisontal"
            case .vertical: "Vertikal"
            case .length(_, let v): "Lengde \(Int(v.rounded()))"
            case .distance(_, _, let v): "Avstand \(Int(v.rounded()))"
            case .parallel: "Parallell"
            case .perpendicular: "Vinkelrett"
            case .angle(_, _, let d): "Vinkel \(Int(d.rounded()))°"
            case .equalLength: "Lik lengde"
            }
        }

        public var lines: [UUID] {
            switch self {
            case .horizontal(let l), .vertical(let l), .length(let l, _), .pointOnLine(_, let l): [l]
            case .parallel(let a, let b), .perpendicular(let a, let b), .angle(let a, let b, _), .equalLength(let a, let b): [a, b]
            case .distance: []
            }
        }
    }

    public var points: [Point]
    public var lines: [Line]
    public var constraints: [Constraint]
    public var baseZ: Double
    /// Wall parameters used when walls are generated from the sketch.
    public var wallThickness: Double
    public var wallHeight: Double
    public var wallsAreExterior: Bool

    public init(points: [Point] = [], lines: [Line] = [], constraints: [Constraint] = [], baseZ: Double = 0,
                wallThickness: Double = 100, wallHeight: Double = 2400, wallsAreExterior: Bool = false) {
        self.points = points
        self.lines = lines
        self.constraints = constraints
        self.baseZ = baseZ
        self.wallThickness = wallThickness
        self.wallHeight = wallHeight
        self.wallsAreExterior = wallsAreExterior
    }

    public func point(_ id: UUID) -> Point? { points.first { $0.id == id } }
    public func line(_ id: UUID) -> Line? { lines.first { $0.id == id } }
    public func position(_ id: UUID) -> Vec2 { point(id)?.position ?? .zero }

    public func lineLength(_ id: UUID) -> Double {
        guard let l = line(id) else { return 0 }
        return position(l.a).distance(to: position(l.b))
    }

    /// Adds a point, reusing one within tolerance.
    @discardableResult
    public mutating func addPoint(_ p: Vec2, mergeTolerance: Double = 1) -> UUID {
        if let existing = points.first(where: { $0.position.distance(to: p) <= mergeTolerance }) { return existing.id }
        let pt = Point(position: p)
        points.append(pt)
        return pt.id
    }

    /// Adds a line between two positions (merging endpoints with existing points).
    /// With `autoConstrain`, nearly horizontal or vertical lines get that constraint.
    @discardableResult
    public mutating func addLine(from a: Vec2, to b: Vec2, autoConstrain: Bool = true) -> UUID {
        let pa = addPoint(a), pb = addPoint(b)
        let line = Line(a: pa, b: pb)
        lines.append(line)
        if autoConstrain {
            let d = b - a
            if d.length > 1 {
                if abs(d.y) < 0.08 * d.length { constraints.append(.horizontal(line: line.id)) }
                else if abs(d.x) < 0.08 * d.length { constraints.append(.vertical(line: line.id)) }
            }
        }
        return line.id
    }

    public mutating func setLength(_ lineID: UUID, _ value: Double) {
        constraints.removeAll { if case .length(let l, _) = $0 { return l == lineID } else { return false } }
        constraints.append(.length(line: lineID, value: value))
    }

    public mutating func removeLine(_ id: UUID) {
        lines.removeAll { $0.id == id }
        constraints.removeAll { $0.lines.contains(id) }
        pruneUnusedPoints()
    }

    /// Drops points no line uses (and constraints that referred to them).
    public mutating func pruneUnusedPoints() {
        let used = Set(lines.flatMap { [$0.a, $0.b] })
        points.removeAll { !used.contains($0.id) }
        let ids = Set(points.map(\.id))
        constraints.removeAll { c in
            switch c {
            case .distance(let a, let b, _): !ids.contains(a) || !ids.contains(b)
            case .pointOnLine(let p, _): !ids.contains(p)
            default: false
            }
        }
    }

    /// If the point lies within `tolerance` of a line it does not belong to, moves it onto
    /// that line and constrains it to stay there. Returns the line.
    @discardableResult
    public mutating func constrainToLine(point id: UUID, tolerance: Double) -> UUID? {
        guard let i = points.firstIndex(where: { $0.id == id }) else { return nil }
        let p = points[i].position
        var best: (line: Line, proj: Vec2, dist: Double)? = nil
        for l in lines where l.a != id && l.b != id {
            let a = position(l.a), b = position(l.b)
            let d = b - a
            guard d.length > 1 else { continue }
            let t = min(max((p - a).dot(d) / d.dot(d), 0), 1)
            let q = a + d * t
            let dist = q.distance(to: p)
            if dist <= tolerance, dist < (best?.dist ?? .infinity) { best = (l, q, dist) }
        }
        guard let best else { return nil }
        points[i].position = best.proj
        if !constraints.contains(.pointOnLine(point: id, line: best.line.id)) {
            constraints.append(.pointOnLine(point: id, line: best.line.id))
        }
        return best.line.id
    }

    /// Nearest endpoint of a line to a point (for "distance from the corner" dimensions).
    public func nearestEndpoint(of lineID: UUID, to p: Vec2) -> UUID? {
        guard let l = line(lineID) else { return nil }
        return position(l.a).distance(to: p) <= position(l.b).distance(to: p) ? l.a : l.b
    }

    public mutating func setDistance(from a: UUID, to b: UUID, _ value: Double) {
        constraints.removeAll { if case .distance(let x, let y, _) = $0 { return Set([x, y]) == Set([a, b]) } else { return false } }
        constraints.append(.distance(from: a, to: b, value: value))
    }

    /// Lines ordered into connected chains (open polylines or closed loops).
    public func chains() -> [(points: [UUID], closed: Bool)] {
        var adjacency: [UUID: [UUID]] = [:]
        for l in lines {
            adjacency[l.a, default: []].append(l.b)
            adjacency[l.b, default: []].append(l.a)
        }
        var visitedLines = Set<String>()
        func key(_ a: UUID, _ b: UUID) -> String { a.uuidString < b.uuidString ? "\(a)-\(b)" : "\(b)-\(a)" }
        var out: [(points: [UUID], closed: Bool)] = []
        // Start chains at endpoints (degree 1) first, then anything left (loops).
        let starts = points.map(\.id).sorted { (adjacency[$0]?.count ?? 0) < (adjacency[$1]?.count ?? 0) }
        for start in starts {
            guard let neighbours = adjacency[start] else { continue }
            for first in neighbours where !visitedLines.contains(key(start, first)) {
                var chain = [start, first]
                visitedLines.insert(key(start, first))
                var current = first
                var closed = false
                while true {
                    let nexts = (adjacency[current] ?? []).filter { !visitedLines.contains(key(current, $0)) }
                    guard nexts.count == 1 || (nexts.count > 1 && (adjacency[current]?.count ?? 0) == 2) else { break }
                    let n = nexts[0]
                    visitedLines.insert(key(current, n))
                    if n == start { closed = true; break }
                    chain.append(n)
                    current = n
                }
                out.append((chain, closed))
            }
        }
        return out
    }
}

/// Levenberg–Marquardt solver over the free point coordinates with a numeric Jacobian.
/// Sketches here have tens of points, so simplicity beats cleverness.
public enum SketchSolver {
    public struct Result: Sendable, Equatable {
        public var sketch: Sketch2D
        public var converged: Bool
        public var maxResidual: Double
        public var iterations: Int
    }

    public static func solve(_ input: Sketch2D, maxIterations: Int = 60, tolerance: Double = 1e-6) -> Result {
        var sketch = input
        let free = sketch.points.indices.filter { !sketch.points[$0].fixed }
        guard !free.isEmpty, !sketch.constraints.isEmpty else {
            return Result(sketch: sketch, converged: true, maxResidual: 0, iterations: 0)
        }
        var x: [Double] = free.flatMap { [sketch.points[$0].position.x, sketch.points[$0].position.y] }
        func apply(_ x: [Double], to s: inout Sketch2D) {
            for (k, i) in free.enumerated() { s.points[i].position = Vec2(x[2 * k], x[2 * k + 1]) }
        }
        func residuals(_ x: [Double]) -> [Double] {
            var s = sketch
            apply(x, to: &s)
            return SketchSolver.residuals(s)
        }
        var lambda = 1e-3
        var r = residuals(x)
        var iterations = 0
        while iterations < maxIterations, (r.map { abs($0) }.max() ?? 0) > tolerance {
            iterations += 1
            let n = x.count, m = r.count
            // Jacobian by central differences.
            var J = [[Double]](repeating: [Double](repeating: 0, count: n), count: m)
            for j in 0..<n {
                let h = 1e-3
                var xp = x, xm = x
                xp[j] += h; xm[j] -= h
                let rp = residuals(xp), rm = residuals(xm)
                for i in 0..<m { J[i][j] = (rp[i] - rm[i]) / (2 * h) }
            }
            // Normal equations (JᵀJ + λ diag) δ = −Jᵀr
            var A = [[Double]](repeating: [Double](repeating: 0, count: n), count: n)
            var g = [Double](repeating: 0, count: n)
            for i in 0..<m {
                for a in 0..<n {
                    g[a] -= J[i][a] * r[i]
                    for b in 0..<n { A[a][b] += J[i][a] * J[i][b] }
                }
            }
            for a in 0..<n { A[a][a] += lambda * max(A[a][a], 1e-9) + 1e-9 }
            guard let delta = solveLinear(A, g) else { break }
            let xNew = zip(x, delta).map { $0 + $1 }
            let rNew = residuals(xNew)
            let costOld = r.reduce(0) { $0 + $1 * $1 }, costNew = rNew.reduce(0) { $0 + $1 * $1 }
            if costNew < costOld {
                x = xNew
                r = rNew
                lambda = max(lambda / 3, 1e-9)
            } else {
                lambda = min(lambda * 10, 1e6)
            }
        }
        apply(x, to: &sketch)
        let maxR = r.map { abs($0) }.max() ?? 0
        return Result(sketch: sketch, converged: maxR <= tolerance * 10, maxResidual: maxR, iterations: iterations)
    }

    /// One residual per scalar equation. Scaled so lengths and angles are comparable.
    static func residuals(_ s: Sketch2D) -> [Double] {
        var out: [Double] = []
        func dir(_ id: UUID) -> Vec2? {
            guard let l = s.line(id) else { return nil }
            return s.position(l.b) - s.position(l.a)
        }
        for c in s.constraints {
            switch c {
            case .horizontal(let l):
                if let d = dir(l) { out.append(d.y) }
            case .vertical(let l):
                if let d = dir(l) { out.append(d.x) }
            case .length(let l, let v):
                if let d = dir(l) { out.append(d.length - v) }
            case .distance(let p, let q, let v):
                out.append(s.position(p).distance(to: s.position(q)) - v)
            case .parallel(let a, let b):
                if let d1 = dir(a), let d2 = dir(b) { out.append(d1.cross(d2) / max(1, d2.length)) }
            case .perpendicular(let a, let b):
                if let d1 = dir(a), let d2 = dir(b) { out.append(d1.dot(d2) / max(1, d2.length)) }
            case .angle(let a, let b, let degrees):
                if let d1 = dir(a), let d2 = dir(b) {
                    var diff = atan2(d1.cross(d2), d1.dot(d2)) - degrees * .pi / 180
                    while diff > .pi { diff -= 2 * .pi }
                    while diff < -.pi { diff += 2 * .pi }
                    out.append(diff * 1000)   // radians scaled to be mm-like
                }
            case .equalLength(let a, let b):
                if let d1 = dir(a), let d2 = dir(b) { out.append(d1.length - d2.length) }
            case .pointOnLine(let p, let l):
                if let line = s.line(l), let d = dir(l) { out.append(d.cross(s.position(p) - s.position(line.a)) / max(1, d.length)) }
            }
        }
        return out
    }

    /// Gaussian elimination with partial pivoting.
    static func solveLinear(_ A: [[Double]], _ b: [Double]) -> [Double]? {
        let n = b.count
        var M = A
        var v = b
        for col in 0..<n {
            var pivot = col
            for r in (col + 1)..<n where abs(M[r][col]) > abs(M[pivot][col]) { pivot = r }
            if abs(M[pivot][col]) < 1e-15 { return nil }
            if pivot != col { M.swapAt(pivot, col); v.swapAt(pivot, col) }
            for r in (col + 1)..<n {
                let f = M[r][col] / M[col][col]
                if f == 0 { continue }
                for c in col..<n { M[r][c] -= f * M[col][c] }
                v[r] -= f * v[col]
            }
        }
        var x = [Double](repeating: 0, count: n)
        for r in stride(from: n - 1, through: 0, by: -1) {
            var sum = v[r]
            for c in (r + 1)..<n { sum -= M[r][c] * x[c] }
            x[r] = sum / M[r][r]
        }
        return x
    }
}

/// Geometry for showing a sketch in 3D: thin bars for lines, small cubes for points.
public enum SketchGenerator {
    public static func mesh(_ s: Sketch2D) -> TriMesh {
        var mesh = TriMesh()
        let z = s.baseZ + 5
        for l in s.lines {
            let a = s.position(l.a), b = s.position(l.b)
            let d = b - a
            guard d.length > 1 else { continue }
            let n = d.perpendicular.normalized * 6
            let ring = [a + n, b + n, b - n, a - n]
            mesh.append(TriMesh.extrude(Polygon2(outer: ring).normalized(), on: Plane(origin: Vec3(0, 0, z), normal: .unitZ), height: 12))
        }
        for p in s.points {
            mesh.append(TriMesh.box(origin: Vec3(p.position.x - 20, p.position.y - 20, z - 8), size: Vec3(40, 40, 28)))
        }
        return mesh
    }

    public static func snapPoints(_ s: Sketch2D) -> [Vec3] {
        s.points.map { Vec3($0.position.x, $0.position.y, s.baseZ) }
    }

    /// Wall specs for every chain of the sketch, with the sketch's line ids recorded so
    /// openings can follow when the sketch is re-solved.
    public static func walls(from s: Sketch2D) -> [WallSpec] {
        s.chains().compactMap { chain in
            guard chain.points.count >= 2 else { return nil }
            var ids: [UUID] = []
            for i in 0..<(chain.closed ? chain.points.count : chain.points.count - 1) {
                let a = chain.points[i], b = chain.points[(i + 1) % chain.points.count]
                if let l = s.lines.first(where: { ($0.a == a && $0.b == b) || ($0.a == b && $0.b == a) }) { ids.append(l.id) }
            }
            var spec = WallSpec(points: chain.points.map { s.position($0) }, closed: chain.closed, thickness: s.wallThickness,
                                height: s.wallHeight, baseZ: s.baseZ, isExterior: s.wallsAreExterior)
            spec.sketchLines = ids
            return spec
        }
    }
}
