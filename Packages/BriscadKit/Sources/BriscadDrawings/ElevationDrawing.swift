import BriscadCore
import BriscadGeometry
import BriscadModel
import BriscadParametric
import Foundation

/// Elevations (facades and interior elevations) and sections drawn with a painter's
/// algorithm over the model's triangles: every triangle facing the viewer is filled in
/// far-to-near order and its feature edges stroked, so nearer geometry hides what is
/// behind it. Dimensions are added for levels.
public enum ElevationDrawing {
    public enum Direction: String, CaseIterable, Sendable {
        case north, south, east, west
        public var title: String {
            switch self { case .north: "Fasade nord"; case .south: "Fasade sør"; case .east: "Fasade øst"; case .west: "Fasade vest" }
        }
        /// Direction the viewer looks along.
        public var viewDirection: Vec3 {
            switch self { case .north: Vec3(0, -1, 0); case .south: Vec3(0, 1, 0); case .east: Vec3(-1, 0, 0); case .west: Vec3(1, 0, 0) }
        }
    }

    public struct Options: Sendable {
        public var projectName = "Briscad"
        public var scale: Double? = nil
        public var pageWidth = DrawingPage.a3Landscape.width
        public var pageHeight = DrawingPage.a3Landscape.height
        public var margin = 15.0
        public var date = Date()
        /// Geometry nearer the viewer than this signed distance along the view direction
        /// is cut away (section). Nil draws everything.
        public var clipDistance: Double? = nil
        public var showLevels = true
        public init() {}
    }

    public static func facades(for model: Model, options: Options = Options()) -> [DrawingPage] {
        Direction.allCases.map { page(for: model, direction: $0, title: $0.title, options: options) }
    }

    /// A section looking along `direction`, cutting at the given signed distance along it
    /// (world mm from the origin projected on the view direction).
    public static func section(for model: Model, direction: Direction, at distance: Double, title: String, options: Options = Options()) -> DrawingPage {
        var o = options
        o.clipDistance = distance
        return page(for: model, direction: direction, title: title, options: o)
    }

    /// A section along any plane: the viewer stands on the side the normal points to (the
    /// side that is cut away) and looks back through the plane. Cut solids are filled.
    public static func section(for model: Model, planePoint: Vec3, normal: Vec3, title: String, options: Options = Options()) -> DrawingPage {
        let view = -normal.normalized
        var o = options
        o.clipDistance = planePoint.dot(view)
        // Up on the sheet: plumb for a vertical cut; north for a horizontal one.
        let up = abs(view.z) < 0.9 ? (Vec3.unitZ - view * view.z).normalized : (Vec3.unitY - view * view.y).normalized
        if abs(view.z) >= 0.9 { o.showLevels = false }
        return page(for: model, view: view, up: up, title: title, options: o)
    }

    public static func page(for model: Model, direction: Direction, title: String, options o: Options) -> DrawingPage {
        page(for: model, view: direction.viewDirection, up: .unitZ, title: title, options: o)
    }

    public static func page(for model: Model, view: Vec3, up: Vec3, title: String, options o: Options) -> DrawingPage {
        // Screen basis: right and up for this view.
        let right = view.cross(up).normalized
        func sx(_ p: Vec3) -> Vec2 { Vec2(p.dot(right), p.dot(up)) }
        func depth(_ p: Vec3) -> Double { p.dot(view) }

        struct Tri { var a: Vec2; var b: Vec2; var c: Vec2; var depth: Double; var edges: [(Vec2, Vec2)]; var shade: Double }
        var tris: [Tri] = []
        var bounds = BBox.empty
        /// Where the cut plane slices each solid: segments, chained into filled loops later.
        var cutLoops: [[Vec2]] = []
        /// Cuts through open surfaces (terrain): profile lines.
        var cutProfiles: [[Vec2]] = []
        /// The part of a segment at or behind the cut (nil if it is wholly in front).
        func clipSegment(_ a: Vec3, _ b: Vec3, _ clip: Double) -> (Vec3, Vec3)? {
            let da = depth(a) - clip, db = depth(b) - clip
            if da >= 0, db >= 0 { return (a, b) }
            if da < 0, db < 0 { return nil }
            let x = a + (b - a) * (da / (da - db))
            return da >= 0 ? (a, x) : (x, b)
        }

        // Free meshes (terrain) come last and are kept to a margin round the building, so they
        // neither set the sheet's extent nor run off it.
        func isFreeMesh(_ e: Entity) -> Bool { if case .mesh = e.content { true } else { false } }
        let entities = model.drawableEntities.filter { !isFreeMesh($0) } + model.drawableEntities.filter(isFreeMesh)
        var limit: BBox? = nil
        for e in entities {
            guard let mesh = e.localMesh() else { continue }
            let free = isFreeMesh(e)
            if free, limit == nil {
                let b = bounds.isEmpty ? BBox(min: Vec3(-1e9, -1e9, 0), max: Vec3(1e9, 1e9, 0)) : bounds
                limit = BBox(min: b.min - Vec3(3000, 3000, 0), max: b.max + Vec3(3000, 3000, 0))
            }
            func inside(_ q: Vec2) -> Bool {
                guard free, let l = limit else { return true }
                return q.x >= l.min.x && q.x <= l.max.x && q.y >= l.min.y && q.y <= l.max.y
            }
            let world = model.worldTransform(of: e.id)
            let positions = mesh.positions.map { world.apply(toPoint: $0) }
            // Feature edges of this mesh, by triangle.
            var edgeOwners: [UInt64: [Int]] = [:]
            var featureKeys = Set<UInt64>()
            for (a, b) in mesh.featureEdges { featureKeys.insert(UInt64(min(a, b)) << 32 | UInt64(max(a, b))) }
            var i = 0
            var t = 0
            while i + 2 < mesh.indices.count {
                let ia = mesh.indices[i], ib = mesh.indices[i + 1], ic = mesh.indices[i + 2]
                for (x, y) in [(ia, ib), (ib, ic), (ic, ia)] {
                    let key = UInt64(min(x, y)) << 32 | UInt64(max(x, y))
                    if featureKeys.contains(key) { edgeOwners[key, default: []].append(t) }
                }
                i += 3; t += 1
            }
            i = 0; t = 0
            var cutSegments: [(Vec2, Vec2)] = []
            while i + 2 < mesh.indices.count {
                defer { i += 3; t += 1 }
                let ia = Int(mesh.indices[i]), ib = Int(mesh.indices[i + 1]), ic = Int(mesh.indices[i + 2])
                let pa = positions[ia], pb = positions[ib], pc = positions[ic]
                let n = (pb - pa).cross(pc - pa)
                guard !n.isZeroLength else { continue }
                let facing = n.dot(view) < 0
                // Clip the triangle to the part at or behind the cut.
                var poly = [pa, pb, pc]
                if let clip = o.clipDistance {
                    let ds = poly.map { depth($0) - clip }
                    if ds.allSatisfy({ $0 < 0 }) { continue }
                    if ds.contains(where: { $0 < 0 }) {
                        var out: [Vec3] = [], cutPts: [Vec3] = []
                        for k in 0..<3 {
                            let p = poly[k], q = poly[(k + 1) % 3], dp = ds[k], dq = ds[(k + 1) % 3]
                            if dp >= 0 { out.append(p) }
                            if (dp >= 0) != (dq >= 0) {
                                let x = p + (q - p) * (dp / (dp - dq))
                                out.append(x); cutPts.append(x)
                            }
                        }
                        if cutPts.count == 2, inside(sx(cutPts[0])) || inside(sx(cutPts[1])) { cutSegments.append((sx(cutPts[0]), sx(cutPts[1]))) }
                        poly = out
                    }
                }
                let d = poly.reduce(0.0) { $0 + depth($1) } / Double(poly.count)
                if free, !poly.contains(where: { inside(sx($0)) }) { continue }
                if facing, poly.count >= 3 {
                    var edges: [(Vec2, Vec2)] = []
                    for (x, y) in [(ia, ib), (ib, ic), (ic, ia)] {
                        let key = UInt64(min(x, y)) << 32 | UInt64(max(x, y))
                        guard featureKeys.contains(key) else { continue }
                        if let clip = o.clipDistance {
                            if let (u, v) = clipSegment(positions[x], positions[y], clip) { edges.append((sx(u), sx(v))) }
                        } else {
                            edges.append((sx(positions[x]), sx(positions[y])))
                        }
                    }
                    let shade = 1 - 0.25 * max(0, -n.normalized.dot(Vec3(0.3, -0.5, 0.8).normalized))
                    for k in 1..<(poly.count - 1) {
                        tris.append(Tri(a: sx(poly[0]), b: sx(poly[k]), c: sx(poly[k + 1]), depth: d, edges: k == 1 ? edges : [], shade: min(1, shade + 0.15)))
                    }
                }
                if !free { for p in poly { bounds.expand(Vec3(sx(p).x, sx(p).y, 0)) } }
            }
            let chains = chainLoops(cutSegments)
            cutLoops += chains.closed
            cutProfiles += chains.open
        }
        // Glass and door leaves in wall openings, as fans at the opening's depth.
        for ent in model.allEntities {
            guard let wall = ent.content.wall else { continue }
            let world = model.worldTransform(of: ent.id)
            for (kind, pts) in WallGenerator.generate(wall).openingOutlines {
                let wp = pts.map { world.apply(toPoint: $0) }
                guard wp.count >= 3 else { continue }
                let n = (wp[1] - wp[0]).cross(wp[2] - wp[0])
                // Draw whichever way it faces: openings are seen from both sides.
                _ = n
                let d = wp.reduce(0.0) { $0 + depth($1) } / Double(wp.count) - 1
                if let clip = o.clipDistance, d < clip { continue }
                let shade = kind == .window ? 0.78 : 0.92
                var edges: [(Vec2, Vec2)] = []
                for i in wp.indices { edges.append((sx(wp[i]), sx(wp[(i + 1) % wp.count]))) }
                for i in 1..<(wp.count - 1) {
                    tris.append(Tri(a: sx(wp[0]), b: sx(wp[i]), c: sx(wp[i + 1]), depth: d, edges: i == 1 ? edges : [], shade: shade))
                }
                // Door leaf: a vertical line in the middle for double doors is skipped; mark handle side.
                if kind == .door, wp.count == 4 {
                    let mid = (sx(wp[0]) + sx(wp[1])) * 0.5
                    let top = (sx(wp[3]) + sx(wp[2])) * 0.5
                    _ = mid; _ = top
                }
            }
        }
        // Far first.
        tris.sort { $0.depth > $1.depth }

        if bounds.isEmpty { bounds = BBox(min: .zero, max: Vec3(10_000, 5_000, 0)) }
        let titleBlockHeight = 30.0
        let pad = 1500.0
        let extent = bounds.size + Vec3(2 * pad, 2 * pad, 0)
        let drawW = o.pageWidth - 2 * o.margin, drawH = o.pageHeight - 2 * o.margin - titleBlockHeight
        let scale: Double = o.scale ?? [50.0, 100, 200, 500].first { extent.x / $0 <= drawW && extent.y / $0 <= drawH } ?? 500
        let originModel = Vec2(bounds.min.x - pad, bounds.min.y - pad)
        let offset = Vec2(o.margin + (drawW - extent.x / scale) / 2, o.margin + titleBlockHeight + (drawH - extent.y / scale) / 2)
        func P(_ p: Vec2) -> Vec2 { offset + (p - originModel) / scale }

        var items: [DrawingItem] = []
        for t in tris {
            items.append(.polygon(Polygon2(outer: [P(t.a), P(t.b), P(t.c)]), fill: t.shade, stroke: 0))
            for (a, b) in t.edges { items.append(.line(P(a), P(b), width: 0.2, dashed: false)) }
        }
        // Cut solids (poché): filled dark with a heavy outline, over everything behind.
        for loop in cutLoops {
            items.append(.polygon(Polygon2(outer: loop.map(P)), fill: 0.3, stroke: 0.5))
        }
        for line in cutProfiles where line.count >= 2 {
            items.append(.polyline(line.map(P), width: 0.6, closed: false))
        }
        // Ground line and level lines.
        if o.showLevels, cutProfiles.isEmpty {     // a cut terrain draws the real ground instead
            let groundY = P(Vec2(0, 0)).y
            items.append(.line(Vec2(o.margin + 5, groundY), Vec2(o.pageWidth - o.margin - 5, groundY), width: 0.5, dashed: false))
        }
        if o.showLevels {
            for level in model.settings.sortedLevels {
                let y = P(Vec2(0, level.elevation)).y
                let x0 = P(Vec2(bounds.max.x + 300, 0)).x
                items.append(.line(Vec2(x0, y), Vec2(x0 + 12, y), width: 0.18, dashed: true))
                items.append(.text("\(level.name)  +\(String(format: "%.2f", level.elevation / 1000))", at: Vec2(x0 + 13, y), size: 2.4, angle: 0, align: .left))
            }
            let top = bounds.max.y
            let x0 = P(Vec2(bounds.max.x + 300, 0)).x
            items.append(.text("Møne/topp +\(String(format: "%.2f", top / 1000))", at: Vec2(x0 + 13, P(Vec2(0, top)).y), size: 2.4, angle: 0, align: .left))
        }
        // Frame and title block.
        let pw = o.pageWidth, ph = o.pageHeight, m = o.margin
        items.append(.polyline([Vec2(m, m), Vec2(pw - m, m), Vec2(pw - m, ph - m), Vec2(m, ph - m)], width: 0.5, closed: true))
        items.append(.line(Vec2(m, m + titleBlockHeight), Vec2(pw - m, m + titleBlockHeight), width: 0.5, dashed: false))
        let f = DateFormatter(); f.dateFormat = "dd.MM.yyyy"
        items.append(.text(o.projectName, at: Vec2(m + 5, m + 20), size: 5, angle: 0, align: .left))
        items.append(.text(title, at: Vec2(m + 5, m + 11), size: 4, angle: 0, align: .left))
        items.append(.text("Målestokk 1:\(Int(scale))  ·  \(f.string(from: o.date))", at: Vec2(m + 5, m + 4), size: 2.8, angle: 0, align: .left))
        items.append(.text("Briscad – utkast", at: Vec2(pw - m - 5, m + 4), size: 2.5, angle: 0, align: .right))
        return DrawingPage(width: pw, height: ph, title: title, items: items)
    }

    /// Chains cut segments into closed loops (endpoints matched to 0.5 mm) and open chains
    /// (from surfaces that are not closed solids, such as terrain).
    static func chainLoops(_ segments: [(Vec2, Vec2)]) -> (closed: [[Vec2]], open: [[Vec2]]) {
        func key(_ p: Vec2) -> Int64 { Int64((p.x * 2).rounded()) &* 73_856_093 ^ Int64((p.y * 2).rounded()) &* 19_349_663 }
        var byPoint: [Int64: [Int]] = [:]
        for (i, s) in segments.enumerated() {
            byPoint[key(s.0), default: []].append(i)
            byPoint[key(s.1), default: []].append(i)
        }
        var used = Array(repeating: false, count: segments.count)
        var loops: [[Vec2]] = [], open: [[Vec2]] = []
        for start in segments.indices where !used[start] {
            used[start] = true
            var loop = [segments[start].0, segments[start].1]
            var closed = false
            while loop.count < 10_000 {
                let end = loop.last!
                if loop.count > 2, end.distance(to: loop[0]) < 0.5 { closed = true; loop.removeLast(); break }
                guard let next = byPoint[key(end)]?.first(where: { !used[$0] }) else { break }
                used[next] = true
                let s = segments[next]
                loop.append(s.0.distance(to: end) < s.1.distance(to: end) ? s.1 : s.0)
            }
            if closed, loop.count >= 3 { loops.append(loop) } else if !closed {
                // Extend backwards from the start too, so an open chain comes out whole.
                while loop.count < 10_000, let prev = byPoint[key(loop[0])]?.first(where: { !used[$0] }) {
                    used[prev] = true
                    let s = segments[prev]
                    loop.insert(s.0.distance(to: loop[0]) < s.1.distance(to: loop[0]) ? s.1 : s.0, at: 0)
                }
                open.append(loop)
            }
        }
        return (loops, open)
    }
}
