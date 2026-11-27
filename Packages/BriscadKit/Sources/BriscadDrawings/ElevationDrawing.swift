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

    public static func page(for model: Model, direction: Direction, title: String, options o: Options) -> DrawingPage {
        let view = direction.viewDirection
        // Screen basis: right and up for this view.
        let up = Vec3.unitZ
        let right = view.cross(up).normalized
        func sx(_ p: Vec3) -> Vec2 { Vec2(p.dot(right), p.dot(up)) }
        func depth(_ p: Vec3) -> Double { p.dot(view) }

        struct Tri { var a: Vec2; var b: Vec2; var c: Vec2; var depth: Double; var edges: [(Vec2, Vec2)]; var shade: Double }
        var tris: [Tri] = []
        var bounds = BBox.empty

        for e in model.drawableEntities {
            guard let mesh = e.localMesh() else { continue }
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
            while i + 2 < mesh.indices.count {
                let ia = Int(mesh.indices[i]), ib = Int(mesh.indices[i + 1]), ic = Int(mesh.indices[i + 2])
                let pa = positions[ia], pb = positions[ib], pc = positions[ic]
                let n = (pb - pa).cross(pc - pa)
                let facing = n.dot(view) < 0
                let d = (depth(pa) + depth(pb) + depth(pc)) / 3
                var cut = false
                if let clip = o.clipDistance, [pa, pb, pc].contains(where: { depth($0) < clip }) { cut = true }
                if facing, !cut, !n.isZeroLength {
                    var edges: [(Vec2, Vec2)] = []
                    for (x, y) in [(ia, ib), (ib, ic), (ic, ia)] {
                        let key = UInt64(min(x, y)) << 32 | UInt64(max(x, y))
                        if featureKeys.contains(key) { edges.append((sx(positions[x]), sx(positions[y]))) }
                    }
                    let shade = 1 - 0.25 * max(0, -n.normalized.dot(Vec3(0.3, -0.5, 0.8).normalized))
                    tris.append(Tri(a: sx(pa), b: sx(pb), c: sx(pc), depth: d, edges: edges, shade: min(1, shade + 0.15)))
                }
                for p in [pa, pb, pc] where !cut { bounds.expand(Vec3(sx(p).x, sx(p).y, 0)) }
                i += 3; t += 1
            }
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
        // Ground line and level lines.
        let groundY = P(Vec2(0, 0)).y
        items.append(.line(Vec2(o.margin + 5, groundY), Vec2(o.pageWidth - o.margin - 5, groundY), width: 0.5, dashed: false))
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
}
