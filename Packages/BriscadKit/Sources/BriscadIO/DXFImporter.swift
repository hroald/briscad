import BriscadCore
import simd
import BriscadGeometry
import BriscadModel
import Foundation

/// Reads the drawing primitives of an ASCII DXF file: LINE, LWPOLYLINE, POLYLINE,
/// ARC, CIRCLE (arcs and circles are approximated by segments). Units come from
/// $INSUNITS (default millimetres).
public enum DXFImporter {
    public struct Segment: Sendable, Equatable { public var a: Vec2; public var b: Vec2; public var layer: String }

    public struct Drawing: Sendable {
        public var segments: [Segment]
        public var unitScale: Double      // multiply by this to get millimetres
        public var layers: [String] { Array(Set(segments.map(\.layer))).sorted() }
        public var bounds: (min: Vec2, max: Vec2)? {
            guard let f = segments.first else { return nil }
            var lo = f.a, hi = f.a
            for s in segments { for p in [s.a, s.b] { lo = simd_min(lo, p); hi = simd_max(hi, p) } }
            return (lo, hi)
        }
    }

    public static func parse(_ text: String) -> Drawing {
        let lines = text.split(omittingEmptySubsequences: false, whereSeparator: { $0 == "\n" || $0 == "\r\n" }).map { $0.trimmingCharacters(in: .whitespaces) }
        var pairs: [(Int, String)] = []
        var i = 0
        while i + 1 < lines.count {
            if let code = Int(lines[i]) { pairs.append((code, lines[i + 1])) }
            i += 2
        }
        var segments: [Segment] = []
        var unitScale = 1.0
        var idx = 0
        func value(_ code: Int, from start: Int, until end: Int) -> String? {
            var j = start
            while j < end { if pairs[j].0 == code { return pairs[j].1 }; j += 1 }
            return nil
        }
        // Header units.
        while idx < pairs.count {
            if pairs[idx].0 == 9, pairs[idx].1 == "$INSUNITS", idx + 1 < pairs.count, let u = Int(pairs[idx + 1].1) {
                unitScale = [1: 25.4, 4: 1, 5: 10, 6: 1000][u] ?? 1
            }
            if pairs[idx].0 == 2, pairs[idx].1 == "ENTITIES" { break }
            idx += 1
        }
        // Entities: each starts with (0, TYPE) and runs until the next code 0.
        var starts: [Int] = []
        for j in idx..<pairs.count where pairs[j].0 == 0 { starts.append(j) }
        starts.append(pairs.count)
        var polyline: (points: [Vec2], layer: String, closed: Bool)? = nil
        for k in 0..<(starts.count - 1) {
            let s = starts[k], e = starts[k + 1]
            let type = pairs[s].1
            let layer = value(8, from: s, until: e) ?? "0"
            func d(_ code: Int) -> Double? { value(code, from: s, until: e).flatMap(Double.init) }
            switch type {
            case "LINE":
                if let x1 = d(10), let y1 = d(20), let x2 = d(11), let y2 = d(21) {
                    segments.append(Segment(a: Vec2(x1, y1), b: Vec2(x2, y2), layer: layer))
                }
            case "LWPOLYLINE":
                var pts: [Vec2] = []
                var x: Double? = nil
                for j in s..<e {
                    if pairs[j].0 == 10 { x = Double(pairs[j].1) }
                    if pairs[j].0 == 20, let xx = x, let y = Double(pairs[j].1) { pts.append(Vec2(xx, y)); x = nil }
                }
                let closed = (Int(value(70, from: s, until: e) ?? "0") ?? 0) & 1 == 1
                for j in 0..<max(0, pts.count - 1) { segments.append(Segment(a: pts[j], b: pts[j + 1], layer: layer)) }
                if closed, pts.count > 2 { segments.append(Segment(a: pts[pts.count - 1], b: pts[0], layer: layer)) }
            case "POLYLINE":
                polyline = ([], layer, (Int(value(70, from: s, until: e) ?? "0") ?? 0) & 1 == 1)
            case "VERTEX":
                if let x = d(10), let y = d(20) { polyline?.points.append(Vec2(x, y)) }
            case "SEQEND":
                if let p = polyline {
                    for j in 0..<max(0, p.points.count - 1) { segments.append(Segment(a: p.points[j], b: p.points[j + 1], layer: p.layer)) }
                    if p.closed, p.points.count > 2 { segments.append(Segment(a: p.points[p.points.count - 1], b: p.points[0], layer: p.layer)) }
                }
                polyline = nil
            case "ARC", "CIRCLE":
                guard let cx = d(10), let cy = d(20), let r = d(40) else { continue }
                var a0 = (d(50) ?? 0) * .pi / 180, a1 = (d(51) ?? 360) * .pi / 180
                if type == "CIRCLE" { a0 = 0; a1 = 2 * .pi }
                while a1 <= a0 { a1 += 2 * .pi }
                let n = max(8, Int((a1 - a0) / (.pi / 16)))
                var prev = Vec2(cx + cos(a0) * r, cy + sin(a0) * r)
                for j in 1...n {
                    let a = a0 + (a1 - a0) * Double(j) / Double(n)
                    let p = Vec2(cx + cos(a) * r, cy + sin(a) * r)
                    segments.append(Segment(a: prev, b: p, layer: layer))
                    prev = p
                }
            default:
                break
            }
        }
        return Drawing(segments: segments, unitScale: unitScale)
    }

    /// Builds one group per layer with the drawing's lines as sketch edges (no face
    /// detection, so large drawings import quickly). `scale` multiplies drawing units
    /// after the unit conversion, e.g. 100 for a 1:100 sheet drawn in paper millimetres.
    public static func entities(for drawing: Drawing, scale: Double = 1, origin: Vec2 = .zero, z: Double = 0, namePrefix: String = "DXF") -> [Entity] {
        var out: [Entity] = []
        let factor = drawing.unitScale * scale
        for layer in drawing.layers {
            let segs = drawing.segments.filter { $0.layer == layer }
            var mesh = SketchMesh()
            mesh.addEdges(segs.map { (Vec3(($0.a.x - origin.x) * factor, ($0.a.y - origin.y) * factor, 0), Vec3(($0.b.x - origin.x) * factor, ($0.b.y - origin.y) * factor, 0)) })
            guard !mesh.isEmpty else { continue }
            out.append(Entity(name: "\(namePrefix) \(layer)", transform: .translation(Vec3(0, 0, z)), content: .group, geometry: mesh))
        }
        return out
    }
}
