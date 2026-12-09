import BriscadCore
import BriscadGeometry
import BriscadModel
import Foundation

/// Workshop drawing of a small object built of named pieces (a bread board, a box): seen from
/// above and from the front, a cross-section through the middle at a larger scale with every
/// thickness, gap and height dimensioned, and the parts list. The pieces are drawn as their
/// bounding boxes, which is what they are for square-sawn joinery.
public enum PartsDrawing {
    public struct Options: Sendable {
        public var projectName = "Briscad"
        public var title = "Arbeidstegning"
        public var pageWidth = DrawingPage.a3Landscape.width
        public var pageHeight = DrawingPage.a3Landscape.height
        public var margin = 15.0
        public var date = Date()
        public init() {}
    }

    struct Piece { var name: String; var box: BBox; var part: MeshPart }

    /// Every named piece of every mesh in the model, in world coordinates.
    static func pieces(in model: Model) -> [Piece] {
        var out: [Piece] = []
        for e in model.allEntities {
            guard case .mesh(let mesh) = e.content, !mesh.parts.isEmpty else { continue }
            let t = model.worldTransform(of: e.id)
            for p in mesh.parts {
                let idx = mesh.indices[(p.firstTriangle * 3)..<((p.firstTriangle + p.triangleCount) * 3)]
                let box = BBox(points: idx.map { mesh.positions[Int($0)] }).transformed(by: t)
                out.append(Piece(name: p.name, box: box, part: p))
            }
        }
        return out
    }

    static func mm(_ v: Double) -> String {
        let r = (v * 10).rounded() / 10
        return r == r.rounded() ? "\(Int(r))" : String(format: "%.1f", r).replacingOccurrences(of: ".", with: ",")
    }

    static func dim(_ items: inout [DrawingItem], _ a: Vec2, _ b: Vec2, _ label: String, size: Double = 2.4) {
        items.append(.line(a, b, width: 0.18, dashed: false))
        let dir = (b - a).normalized, tick = (dir + dir.perpendicular).normalized * 1.1
        for p in [a, b] { items.append(.line(p - tick, p + tick, width: 0.3, dashed: false)) }
        let angle = atan2(dir.y, dir.x), up = dir.perpendicular
        items.append(.text(label, at: (a + b) / 2 + up * 1.0, size: size, angle: angle, align: .center))
    }

    /// A chain of dimensions through `stops` (model units along one axis), drawn on paper from
    /// `paper(stop)`; labels of narrow segments are lifted alternately so they don't collide.
    static func chain(_ items: inout [DrawingItem], _ stops: [Double], paper: (Double) -> Vec2, size: Double = 2.2, minLabelGap: Double = 4) {
        let s = merged(stops)
        guard s.count > 1 else { return }
        let a = paper(s.first!), b = paper(s.last!)
        items.append(.line(a, b, width: 0.18, dashed: false))
        let dir = (b - a).normalized, tick = (dir + dir.perpendicular).normalized * 1.0, up = dir.perpendicular
        let angle = atan2(dir.y, dir.x)
        for v in s { let p = paper(v); items.append(.line(p - tick, p + tick, width: 0.3, dashed: false)) }
        var lift = false
        for (v0, v1) in zip(s, s.dropFirst()) {
            let p0 = paper(v0), p1 = paper(v1)
            let narrow = (p1 - p0).length < minLabelGap
            lift = narrow ? !lift : false
            let at = (p0 + p1) / 2 + up * (lift ? 3.6 : 1.0)
            items.append(.text(mm(v1 - v0), at: at, size: size, angle: angle, align: .center))
        }
    }

    static func merged(_ v: [Double]) -> [Double] {
        var out: [Double] = []
        for x in v.sorted() where !out.contains(where: { abs($0 - x) < 0.6 }) { out.append(x) }
        return out
    }

    public static func page(for model: Model, options o: Options = Options()) -> DrawingPage? {
        let ps = pieces(in: model)
        guard !ps.isEmpty else { return nil }
        var all = BBox.empty
        for p in ps { all.expand(p.box) }
        let X = all.size.x, Y = all.size.y, Z = all.size.z
        let x0 = all.min.x, y0 = all.min.y, z0 = all.min.z
        let scales: [Double] = [1, 2, 2.5, 4, 5, 10, 20]
        let k = scales.first { X / $0 <= 180 && Y / $0 <= 100 && Z / $0 <= 40 } ?? 20
        let ks = scales.first { Y / $0 <= 240 && Z / $0 <= 45 } ?? k
        let m = o.margin, titleTop = m + SheetDecor.titleBlockHeight
        var items: [DrawingItem] = []
        func rect(_ a: Vec2, _ b: Vec2, fill: Double, stroke: Double, dashed: Bool = false) {
            let pts = [a, Vec2(b.x, a.y), b, Vec2(a.x, b.y)]
            if dashed { items.append(.polyline(pts, width: stroke, closed: true, dashed: true)) }
            else { items.append(.polygon(Polygon2(outer: pts), fill: fill, stroke: stroke)) }
        }

        // Seen from above: lower pieces first so the upper ones cover them; pieces hidden under
        // others outlined dashed on top.
        let top0 = Vec2(m + 28, o.pageHeight - m - 14 - Y / k)
        func T(_ x: Double, _ y: Double) -> Vec2 { top0 + Vec2(x - x0, y - y0) / k }
        items.append(.text("SETT OVENFRA  1:\(mm(k))", at: Vec2(top0.x, o.pageHeight - m - 8), size: 3.2, angle: 0, align: .left))
        for p in ps.sorted(by: { $0.box.max.z < $1.box.max.z }) {
            rect(T(p.box.min.x, p.box.min.y), T(p.box.max.x, p.box.max.y), fill: 1, stroke: 0.35)
        }
        func overlapsXY(_ a: BBox, _ b: BBox) -> Bool {
            a.min.x < b.max.x - 0.5 && b.min.x < a.max.x - 0.5 && a.min.y < b.max.y - 0.5 && b.min.y < a.max.y - 0.5
        }
        let hidden = ps.filter { p in ps.contains { $0.box.max.z > p.box.max.z + 0.5 && overlapsXY($0.box, p.box) } }
        for p in hidden { rect(T(p.box.min.x, p.box.min.y), T(p.box.max.x, p.box.max.y), fill: 1, stroke: 0.15, dashed: true) }
        // Where the short cross pieces sit, along the length; overall length and width.
        let cross = ps.filter { $0.box.size.x < 0.5 * X }
        let chainY = top0.y - 7
        chain(&items, [x0, x0 + X] + cross.flatMap { [$0.box.min.x, $0.box.max.x] }, paper: { Vec2(T($0, y0).x, chainY) })
        dim(&items, Vec2(T(x0, y0).x, chainY - 8), Vec2(T(x0 + X, y0).x, chainY - 8), mm(X))
        let wx = T(x0 + X, y0).x + 7
        dim(&items, Vec2(wx, T(x0, y0).y), Vec2(wx, T(x0, y0 + Y).y), mm(Y))

        // Seen from the front (from -y): far pieces first.
        let frontTop = chainY - 18
        let f0 = Vec2(top0.x, frontTop - 6 - Z / k)
        func F(_ x: Double, _ z: Double) -> Vec2 { f0 + Vec2(x - x0, z - z0) / k }
        items.append(.text("SETT FORFRA  1:\(mm(k))", at: Vec2(f0.x, frontTop), size: 3.2, angle: 0, align: .left))
        for p in ps.sorted(by: { $0.box.min.y > $1.box.min.y }) {
            rect(F(p.box.min.x, p.box.min.z), F(p.box.max.x, p.box.max.z), fill: 1, stroke: 0.35)
        }
        let hx = F(x0 + X, z0).x + 7
        dim(&items, Vec2(hx, F(x0, z0).y), Vec2(hx, F(x0, z0 + Z).y), mm(Z))

        // Section through the middle, looking along +x, at the larger scale.
        let cut = x0 + X / 2
        let secTop = F(x0, z0).y - 12
        let s0 = Vec2(top0.x + 10, secTop - 14 - Z / ks)
        func S(_ y: Double, _ z: Double) -> Vec2 { s0 + Vec2(y - y0, z - z0) / ks }
        items.append(.text("SNITT A–A GJENNOM MIDTEN  1:\(mm(ks))", at: Vec2(top0.x, secTop), size: 3.2, angle: 0, align: .left))
        // The section line in the top view.
        for (a, b) in [(T(cut, y0) - Vec2(0, 1.5), T(cut, y0) - Vec2(0, 5.5)), (T(cut, y0 + Y) + Vec2(0, 1.5), T(cut, y0 + Y) + Vec2(0, 5.5))] {
            items.append(.line(a, b, width: 0.5, dashed: false))
            items.append(.text("A", at: Vec2(a.x + 1.2, min(a.y, b.y) + 0.3), size: 2.6, angle: 0, align: .left))
        }
        let beyond = ps.filter { $0.box.min.x > cut + 0.5 }
        let cutPieces = ps.filter { $0.box.min.x <= cut + 0.5 && $0.box.max.x >= cut - 0.5 }
        for p in beyond { rect(S(p.box.min.y, p.box.min.z), S(p.box.max.y, p.box.max.z), fill: 1, stroke: 0.15) }
        // Larger pieces first, so pieces set into them (a bottom in its groove) show on top.
        for p in cutPieces.sorted(by: { $0.box.size.y * $0.box.size.z > $1.box.size.y * $1.box.size.z }) {
            rect(S(p.box.min.y, p.box.min.z), S(p.box.max.y, p.box.max.z), fill: 0.78, stroke: 0.35)
        }
        chain(&items, cutPieces.flatMap { [$0.box.min.y, $0.box.max.y] }, paper: { Vec2(S($0, z0).x, S(y0, z0 + Z).y + 5) })
        dim(&items, Vec2(S(y0, z0).x, s0.y - 8), Vec2(S(y0 + Y, z0).x, s0.y - 8), mm(Y))
        chain(&items, cutPieces.flatMap { [$0.box.min.z, $0.box.max.z] }, paper: { Vec2(S(y0 + Y, z0).x + 6, S(y0, $0).y) }, minLabelGap: 3)
        // Names of the cut pieces, once each, written inside the piece (upright in narrow ones).
        var named = Set<String>()
        for p in cutPieces.sorted(by: { $0.box.min.y < $1.box.min.y }) {
            let base = p.name.replacingOccurrences(of: #" \d+$"#, with: "", options: .regularExpression)
            let w = p.box.size.y / ks, h = p.box.size.z / ks
            let c = S((p.box.min.y + p.box.max.y) / 2, (p.box.min.z + p.box.max.z) / 2)
            let len = Double(base.count) * 1.25
            if w >= len + 2 && h >= 3.2 {
                guard named.insert(base).inserted else { continue }
                items.append(.text(base, at: c - Vec2(0, 0.9), size: 2.4, angle: 0, align: .center))
            } else if h >= len + 2 && w >= 3.2 {
                guard named.insert(base).inserted else { continue }
                items.append(.text(base, at: c + Vec2(0.9, 0), size: 2.4, angle: .pi / 2, align: .center))
            }
        }

        // Parts list and notes on the right.
        let cx = max(T(x0 + X, y0).x + 24, 250)
        var y = o.pageHeight - m - 8
        func row(_ cols: [(String, Double)], size: Double = 2.4) {
            for (t, x) in cols { items.append(.text(t, at: Vec2(cx + x, y), size: size, angle: 0, align: .left)) }
            y -= size + 2.4
        }
        row([("DELER", 0)], size: 3.2)
        y -= 1
        row([("Del", 0), ("Ant.", 34), ("T × B × L", 46), ("Merknad", 78)])
        items.append(.line(Vec2(cx, y + 3.6), Vec2(o.pageWidth - m - 4, y + 3.6), width: 0.2, dashed: false))
        var groups: [(MeshPart, Int)] = []
        for p in ps.map(\.part) {
            let base = p.name.replacingOccurrences(of: #" \d+$"#, with: "", options: .regularExpression)
            if let i = groups.firstIndex(where: { $0.0.name == base && abs($0.0.length - p.length) < 0.5 && abs($0.0.width - p.width) < 0.5 && abs($0.0.thickness - p.thickness) < 0.5 }) {
                groups[i].1 += 1
            } else { var q = p; q.name = base; groups.append((q, 1)) }
        }
        for (p, n) in groups {
            row([(p.name, 0), ("\(n)", 34), ("\(mm(p.thickness)) × \(mm(p.width)) × \(mm(p.length))", 46), (p.note, 78)], size: 2.3)
        }
        y -= 3
        let materials = Array(Set(groups.map(\.0.material).filter { !$0.isEmpty })).sorted()
        row([("Materiale: \(materials.joined(separator: ", ")). Alle mål i mm, T × B × L = tykkelse × bredde × lengde (lengden langs veden).", 0)], size: 2.2)

        // A 200 mm scale bar for the top and front views, to check the print.
        let bar = Vec2(o.pageWidth - m - 6 - 200 / k - 55, titleTop + 8)
        for (i, (a, b)) in zip([0.0, 50, 100, 150], [50.0, 100, 150, 200]).enumerated() {
            items.append(.polygon(Polygon2(outer: [bar + Vec2(a / k, 0), bar + Vec2(b / k, 0), bar + Vec2(b / k, 2), bar + Vec2(a / k, 2)]), fill: i % 2 == 0 ? 0 : 1, stroke: 0.2))
        }
        for v in [0.0, 100, 200] { items.append(.text(mm(v), at: bar + Vec2(v / k, 3), size: 2.2, angle: 0, align: .center)) }
        items.append(.text("mm (1:\(mm(k))); snittet er i 1:\(mm(ks))", at: bar + Vec2(200 / k + 4, 0.3), size: 2.2, angle: 0, align: .left))
        items.append(.text("Kontroll: linjalen er \(mm(200 / k)) mm på arket ved utskrift på A3 uten skalering.", at: bar - Vec2(0, 4), size: 2.0, angle: 0, align: .left))

        SheetDecor.frame(&items, width: o.pageWidth, height: o.pageHeight, margin: m, project: o.projectName,
                         title: o.title, scaleText: "Målestokk 1:\(mm(k)), snitt 1:\(mm(ks)) på A3", date: o.date, sheetNumber: "D1")
        return DrawingPage(width: o.pageWidth, height: o.pageHeight, title: o.title, items: items)
    }
}
