import BriscadCore
import BriscadGeometry
import Foundation

/// Minimal DXF (R12-compatible ASCII) writer for drawing pages. Units: paper mm; use
/// `scale` to write model millimetres instead (e.g. 100 for a 1:100 sheet).
public enum DXFExporter {
    public static func dxf(_ page: DrawingPage, scale: Double = 1) -> String {
        var out: [String] = []
        func tag(_ code: Int, _ value: String) { out.append("\(code)"); out.append(value) }
        func num(_ v: Double) -> String { String(format: "%.3f", v * scale) }
        tag(0, "SECTION"); tag(2, "HEADER"); tag(9, "$INSUNITS"); tag(70, "4"); tag(0, "ENDSEC")
        tag(0, "SECTION"); tag(2, "TABLES")
        tag(0, "TABLE"); tag(2, "LAYER"); tag(70, "4")
        for layer in ["WALLS", "OPENINGS", "STAIRS", "FURNITURE", "TEXT", "DIMENSIONS", "FRAME"] {
            tag(0, "LAYER"); tag(2, layer); tag(70, "0"); tag(62, "7"); tag(6, "CONTINUOUS")
        }
        tag(0, "ENDTAB"); tag(0, "ENDSEC")
        tag(0, "SECTION"); tag(2, "ENTITIES")
        for item in page.items {
            switch item {
            case .line(let a, let b, _, _):
                tag(0, "LINE"); tag(8, "DIMENSIONS")
                tag(10, num(a.x)); tag(20, num(a.y)); tag(30, "0"); tag(11, num(b.x)); tag(21, num(b.y)); tag(31, "0")
            case .polyline(let pts, _, let closed, _):
                tag(0, "POLYLINE"); tag(8, "STAIRS"); tag(66, "1"); tag(70, closed ? "1" : "0")
                for p in pts { tag(0, "VERTEX"); tag(8, "STAIRS"); tag(10, num(p.x)); tag(20, num(p.y)); tag(30, "0") }
                tag(0, "SEQEND")
            case .polygon(let poly, _, _):
                for ring in [poly.outer] + poly.holes {
                    tag(0, "POLYLINE"); tag(8, "WALLS"); tag(66, "1"); tag(70, "1")
                    for p in ring { tag(0, "VERTEX"); tag(8, "WALLS"); tag(10, num(p.x)); tag(20, num(p.y)); tag(30, "0") }
                    tag(0, "SEQEND")
                }
            case .arc(let c, let r, let start, let end, _):
                tag(0, "ARC"); tag(8, "OPENINGS")
                tag(10, num(c.x)); tag(20, num(c.y)); tag(30, "0"); tag(40, num(r))
                var s = start * 180 / .pi, e = end * 180 / .pi
                while e < s { e += 360 }
                if e - s > 180 { swap(&s, &e) }
                tag(50, String(format: "%.3f", s)); tag(51, String(format: "%.3f", e))
            case .text(let str, let at, let size, let angle, let align):
                tag(0, "TEXT"); tag(8, "TEXT")
                tag(10, num(at.x)); tag(20, num(at.y)); tag(30, "0"); tag(40, num(size))
                tag(1, str); tag(50, String(format: "%.3f", angle * 180 / .pi))
                tag(72, align == .left ? "0" : (align == .center ? "1" : "2"))
                tag(11, num(at.x)); tag(21, num(at.y)); tag(31, "0")
            }
        }
        tag(0, "ENDSEC"); tag(0, "EOF")
        return out.joined(separator: "\n") + "\n"
    }

    public static func write(_ page: DrawingPage, to url: URL, scale: Double = 1) throws {
        try dxf(page, scale: scale).data(using: .utf8)?.write(to: url)
    }
}
