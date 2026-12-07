import BriscadCore
import BriscadGeometry
import BriscadModel
import BriscadParametric
import Foundation

/// Workshop drawing of a bathtub tray: the board seen from above with every pocket's centre
/// measured from the left end and the front edge (ordinate dimensions, so nothing adds up
/// along a chain), the tray seen from the front with its thicknesses, cleats and end pieces,
/// and a table of the pockets (size, depth) and the parts.
public enum TrayDrawing {
    public struct Options: Sendable {
        public var projectName = "Briscad"
        public var pageWidth = DrawingPage.a3Landscape.width
        public var pageHeight = DrawingPage.a3Landscape.height
        public var margin = 15.0
        public var date = Date()
        public init() {}
    }

    /// One page per distinct tray in the model (copies shown empty or upside down share the
    /// page of the first), or only the trays among `ids`.
    public static func pages(for model: Model, only ids: Set<EntityID>? = nil, options o: Options = Options()) -> [DrawingPage] {
        var seen: [TraySpec] = []
        var pages: [DrawingPage] = []
        for e in model.allEntities {
            guard var s = e.content.tray, ids?.contains(e.id) ?? true else { continue }
            s.showContents = false
            guard !seen.contains(s) else { continue }
            seen.append(s)
            pages.append(page(name: e.name, spec: s, number: pages.count + 1, options: o))
        }
        return pages
    }

    /// Where the pockets are measured from: the board's left end and front edge, or for a
    /// framed tray the centre panel's (the piece the pockets are routed in).
    static func datum(_ s: TraySpec) -> Vec2 { s.style == .framed ? Vec2(s.endThickness, s.railThickness) : .zero }

    static func mm(_ v: Double) -> String {
        let r = (v * 10).rounded() / 10
        return r == r.rounded() ? "\(Int(r))" : String(format: "%.1f", r).replacingOccurrences(of: ".", with: ",")
    }

    /// The pocket's size as the workshop needs it.
    static func sizeText(_ p: TraySpec.Pocket) -> String {
        if let len = p.slotLength { return "spor \(mm(len)) × \(mm(p.diameter)), runde ender" }
        guard let a = p.notchAngle, p.notchReach > p.diameter / 2 else { return "Ø\(mm(p.diameter))" }
        let c = cos(a), s = sin(a)
        let towards = abs(c) > abs(s) ? (c > 0 ? "mot høyre" : "mot venstre") : (s > 0 ? "mot bakkant" : "mot fremkant")
        return "Ø\(mm(p.diameter)) + spor \(mm(p.notchWidth)) bredt til \(mm(p.notchReach)) fra senter, \(towards)"
    }

    static func depthText(_ s: TraySpec) -> String {
        switch s.style {
        case .routed, .framed: "\(mm(s.pocketDepth))"
        case .laminated: "gjennom topplag (\(mm(s.thickness - s.pocketDepth)))"
        case .slatted, .gallery: "gjennom holderlist (\(mm(s.holderThickness)))"
        }
    }

    static func circle(_ c: Vec2, _ r: Double, _ n: Int) -> [Vec2] {
        (0..<n).map { k in let a = 2 * Double.pi * Double(k) / Double(n); return c + Vec2(cos(a), sin(a)) * r }
    }

    /// A 200 mm scale bar in 10 mm steps (the first 50 split in 10s, then 50s), to check that
    /// the print came out at scale before measuring off it.
    static func scaleBar(_ items: inout [DrawingItem], at o: Vec2, scale: Double) {
        let stops: [Double] = [0, 10, 20, 30, 40, 50, 100, 150, 200]
        for i in 0..<(stops.count - 1) {
            let x0 = o.x + stops[i] / scale, x1 = o.x + stops[i + 1] / scale
            items.append(.polygon(Polygon2(outer: [Vec2(x0, o.y), Vec2(x1, o.y), Vec2(x1, o.y + 2), Vec2(x0, o.y + 2)]), fill: i % 2 == 0 ? 0 : 1, stroke: 0.2))
        }
        for v in [0.0, 50, 100, 150, 200] {
            items.append(.text(mm(v), at: Vec2(o.x + v / scale, o.y + 3), size: 2.2, angle: 0, align: .center))
        }
        items.append(.text("mm i virkeligheten (1:\(mm(scale)))", at: Vec2(o.x + 200 / scale + 4, o.y + 0.3), size: 2.2, angle: 0, align: .left))
        items.append(.text("Kontroll: hele linjalen er \(mm(200 / scale)) mm på arket når det er skrevet ut på A3 uten skalering.",
                           at: Vec2(o.x, o.y - 4), size: 2.0, angle: 0, align: .left))
    }

    public static func page(name: String, spec s: TraySpec, number: Int, options o: Options) -> DrawingPage {
        var items: [DrawingItem] = []
        let m = o.margin, titleTop = m + SheetDecor.titleBlockHeight
        // The views take the left part of the sheet, the tables a column on the right.
        let tableW = 82.0
        let viewsW = o.pageWidth - 2 * m - tableW - 10
        let below = s.cleatHeight + s.bumperHeight + (s.style == .framed ? s.endDrop : 0)
        let above = s.thickness + max(s.style == .gallery || s.style == .framed ? s.railHeight : 0, s.style == .slatted || s.style == .gallery ? s.holderThickness : 0)
        let viewsH = o.pageHeight - m - titleTop
        let extentH: Double = s.depth + below + above
        let scales: [Double] = [1, 2, 2.5, 4, 5, 10]
        let scale: Double = scales.first { (k: Double) -> Bool in s.length / k <= viewsW - 32 && extentH / k <= viewsH - 75 } ?? 10
        let d = datum(s)

        // Top view: x right, y up (front edge at the bottom), placed under the sheet's top edge.
        let top0 = Vec2(m + 30, o.pageHeight - m - 14 - s.depth / scale)
        func T(_ x: Double, _ y: Double) -> Vec2 { top0 + Vec2(x, y) / scale }
        func T(_ v: Vec2) -> Vec2 { T(v.x, v.y) }
        items.append(.text("SETT OVENFRA  1:\(mm(scale))", at: Vec2(top0.x, o.pageHeight - m - 7), size: 3.2, angle: 0, align: .left))
        items.append(.polygon(Polygon2(outer: s.outline.map(T)), fill: 1, stroke: 0.5))
        switch s.style {
        case .framed:
            let e = s.endThickness, r = s.railThickness
            for x in [e, s.length - e] { items.append(.line(T(x, 0), T(x, s.depth), width: 0.3, dashed: false)) }
            for y in [r, s.depth - r] { items.append(.line(T(e, y), T(s.length - e, y), width: 0.3, dashed: false)) }
        case .gallery:
            let r = s.railThickness
            items.append(.polyline([T(r, r), T(s.length - r, r), T(s.length - r, s.depth - r), T(r, s.depth - r)], width: 0.3, closed: true))
        case .slatted:
            let n = s.slatCount, w = (s.depth - s.slatGap * Double(n - 1)) / Double(n)
            for i in 1..<n {
                let y0 = Double(i) * (w + s.slatGap)
                items.append(.line(T(0, y0 - s.slatGap), T(s.length, y0 - s.slatGap), width: 0.25, dashed: false))
                items.append(.line(T(0, y0), T(s.length, y0), width: 0.25, dashed: false))
            }
        default: break
        }
        if s.style == .slatted || s.style == .gallery {
            for st in s.holderStrips {
                items.append(.polyline([T(st.x0, st.y0), T(st.x1, st.y0), T(st.x1, st.y1), T(st.x0, st.y1)], width: 0.3, closed: true))
            }
        }
        // Cleats and bumpers underneath, dashed.
        if s.style != .framed {
            let (xl, xr) = s.cleatOuterX, y0 = (s.depth - s.cleatLength) / 2
            for x0 in [xl, xr - s.cleatWidth] {
                items.append(.polyline([T(x0, y0), T(x0 + s.cleatWidth, y0), T(x0 + s.cleatWidth, y0 + s.cleatLength), T(x0, y0 + s.cleatLength)], width: 0.2, closed: true, dashed: true))
            }
        }
        for b in s.bumpers { items.append(.polyline(circle(b, s.bumperDiameter / 2, 16).map(T), width: 0.2, closed: true, dashed: true)) }
        // Pockets, their centre lines, drain holes and numbers.
        for (i, p) in s.pockets.enumerated() {
            items.append(.polygon(Polygon2(outer: p.outline.map(T)), fill: 0.88, stroke: 0.4))
            let ext = (p.slotLength.map { $0 / 2 } ?? p.diameter / 2) + 4
            items.append(.line(T(p.center.x - ext, p.center.y), T(p.center.x + ext, p.center.y), width: 0.13, dashed: true))
            let extY = p.diameter / 2 + 4
            items.append(.line(T(p.center.x, p.center.y - extY), T(p.center.x, p.center.y + extY), width: 0.13, dashed: true))
            if s.drainHole > 0 && (s.style == .routed || s.style == .framed || s.style == .laminated) {
                items.append(.polyline(circle(p.center, s.drainHole / 2, 16).map(T), width: 0.25, closed: true))
            }
            let tag = T(p.center) + Vec2(1, 1) * (p.slotLength != nil ? 3.0 : min(p.diameter / 2 / scale * 0.6, 9))
            items.append(.polyline(circle(tag, 2.4, 20), width: 0.25, closed: true))
            items.append(.text("\(i + 1)", at: tag - Vec2(0, 1.1), size: 2.8, angle: 0, align: .center))
        }
        // Ordinate dimensions: every distinct centre x below the view, every centre y at its left.
        func distinct(_ v: [Double]) -> [Double] {
            var out: [Double] = []
            for x in v.sorted() where !out.contains(where: { abs($0 - x) < 0.5 }) { out.append(x) }
            return out
        }
        let xs = distinct(s.pockets.map(\.center.x)), ys = distinct(s.pockets.map(\.center.y))
        let baseY = top0.y - 6, baseX = top0.x - 6
        items.append(.line(Vec2(T(d.x, 0).x, top0.y - 1), Vec2(T(d.x, 0).x, baseY - 15), width: 0.18, dashed: false))
        items.append(.text("0", at: Vec2(T(d.x, 0).x - 0.8, baseY - 14), size: 2.4, angle: .pi / 2, align: .left))
        for x in xs {
            let px = T(x, 0).x
            items.append(.line(Vec2(px, top0.y - 1), Vec2(px, baseY - 15), width: 0.13, dashed: false))
            items.append(.polyline(circle(Vec2(px, baseY), 0.5, 8), width: 0.3, closed: true))
            items.append(.text(mm(x - d.x), at: Vec2(px - 0.8, baseY - 14), size: 2.4, angle: .pi / 2, align: .left))
        }
        items.append(.line(Vec2(top0.x - 1, T(0, d.y).y), Vec2(baseX - 15, T(0, d.y).y), width: 0.18, dashed: false))
        items.append(.text("0", at: Vec2(baseX - 14, T(0, d.y).y + 0.8), size: 2.4, angle: 0, align: .left))
        for y in ys {
            let py = T(0, y).y
            items.append(.line(Vec2(top0.x - 1, py), Vec2(baseX - 15, py), width: 0.13, dashed: false))
            items.append(.polyline(circle(Vec2(baseX, py), 0.5, 8), width: 0.3, closed: true))
            items.append(.text(mm(y - d.y), at: Vec2(baseX - 14, py + 0.8), size: 2.4, angle: 0, align: .left))
        }
        // Overall length under the ordinates, overall depth at the right.
        func dim(_ a: Vec2, _ b: Vec2, _ label: String) {
            items.append(.line(a, b, width: 0.18, dashed: false))
            let dir = (b - a).normalized, tick = (dir + dir.perpendicular).normalized * 1.2
            for p in [a, b] { items.append(.line(p - tick, p + tick, width: 0.3, dashed: false)) }
            let angle = atan2(dir.y, dir.x), up = dir.perpendicular
            items.append(.text(label, at: (a + b) / 2 + up * 1.2, size: 2.6, angle: angle, align: .center))
        }
        let lenY = baseY - 22
        for x in [0, s.length] { items.append(.line(Vec2(T(x, 0).x, top0.y - 1), Vec2(T(x, 0).x, lenY - 1.5), width: 0.13, dashed: false)) }
        dim(Vec2(T(0, 0).x, lenY), Vec2(T(s.length, 0).x, lenY), mm(s.length))
        let depX = T(s.length, 0).x + 8
        for y in [0, s.depth] { items.append(.line(Vec2(T(s.length, 0).x + 1, T(0, y).y), Vec2(depX + 1.5, T(0, y).y), width: 0.13, dashed: false)) }
        dim(Vec2(depX, T(0, 0).y), Vec2(depX, T(0, s.depth).y), mm(s.depth))
        // The label in the widest gap between the ordinates, clear of their lines.
        let stopsX = [0.0] + xs + [s.length]
        let gap = zip(stopsX, stopsX.dropFirst()).max { ($0.1 - $0.0) < ($1.1 - $1.0) }!
        items.append(.text("fremkant (mot den som bader)", at: Vec2(T((gap.0 + gap.1) / 2, 0).x, top0.y - 3.2), size: 2.0, angle: 0, align: .center))

        // Front view, seen from the front edge: x right, z up.
        let frontTop = lenY - 14
        let front0 = Vec2(top0.x, frontTop - 6 - above / scale)
        func F(_ x: Double, _ z: Double) -> Vec2 { front0 + Vec2(x, z) / scale }
        func box(_ x0: Double, _ z0: Double, _ x1: Double, _ z1: Double, fill: Double = 1, dashed: Bool = false) {
            if dashed { items.append(.polyline([F(x0, z0), F(x1, z0), F(x1, z1), F(x0, z1)], width: 0.2, closed: true, dashed: true)) }
            else { items.append(.polygon(Polygon2(outer: [F(x0, z0), F(x1, z0), F(x1, z1), F(x0, z1)]), fill: fill, stroke: 0.4)) }
        }
        items.append(.text("SETT FORFRA  1:\(mm(scale))", at: Vec2(front0.x, frontTop), size: 3.2, angle: 0, align: .left))
        let t = s.thickness
        var heights: [(Double, Double, String)] = []   // (z0, z1, label) dimensioned at the right
        switch s.style {
        case .framed:
            let e = s.endThickness, lip = s.railHeight
            box(e, 0, s.length - e, t + lip)
            items.append(.line(F(e, t), F(s.length - e, t), width: 0.2, dashed: true))
            for x in [0, s.length - e] { box(x, -s.endDrop, x + e, t + lip, fill: 0.93) }
            heights = [(-s.endDrop, 0, "endestykket henger ned"), (0, t, "midtfelt"), (t, t + lip, "rammelist over midtfelt")]
        case .gallery:
            box(0, 0, s.length, t)
            box(0, t, s.length, t + s.railHeight, fill: 0.93)
            for st in s.holderStrips { box(st.x0, t, st.x1, t + s.holderThickness, dashed: true) }
            heights = [(0, t, "bunn"), (t, t + s.railHeight, "kantlist")]
        case .slatted:
            box(0, 0, s.length, t)
            for st in s.holderStrips { box(st.x0, t, st.x1, t + s.holderThickness, fill: 0.93) }
            heights = [(0, t, "lamell"), (t, t + s.holderThickness, "holderlist")]
        case .laminated:
            box(0, 0, s.length, t - s.pocketDepth)
            box(0, t - s.pocketDepth, s.length, t)
            heights = [(0, t - s.pocketDepth, "bunnlag"), (t - s.pocketDepth, t, "topplag")]
        case .routed:
            box(0, 0, s.length, t)
            heights = [(0, t, "brett")]
        }
        if s.style == .routed || s.style == .framed {
            for p in s.pockets {
                let half = p.slotLength.map { $0 / 2 + p.diameter / 2 } ?? p.diameter / 2
                box(p.center.x - half, t - s.pocketDepth, p.center.x + half, t, dashed: true)
            }
            heights.insert((t - s.pocketDepth, t, "lommedybde"), at: heights.count - (s.style == .framed ? 1 : 0))
        }
        if s.style != .framed {
            let (xl, xr) = s.cleatOuterX
            for x0 in [xl, xr - s.cleatWidth] { box(x0, -s.cleatHeight, x0 + s.cleatWidth, 0, fill: 0.93) }
            heights.insert((-s.cleatHeight, 0, "stopplist"), at: 0)
            // Cleat positions from the left end, under the view.
            let cy = F(0, -s.cleatHeight).y - 6
            for x in [0, xl, xr] { items.append(.line(Vec2(F(x, 0).x, F(0, -s.cleatHeight).y - 1), Vec2(F(x, 0).x, cy - 1.5), width: 0.13, dashed: false)) }
            dim(Vec2(F(0, 0).x, cy), Vec2(F(xl, 0).x, cy), mm(xl))
            dim(Vec2(F(xl, 0).x, cy), Vec2(F(xr, 0).x, cy), "\(mm(s.stopSpan)) ytterkant stopplister")
        }
        for b in s.bumpers where b.y < s.depth / 2 {
            box(b.x - s.bumperDiameter / 2, -s.bumperHeight - (s.style == .framed ? 0 : 0), b.x + s.bumperDiameter / 2, 0, fill: 0.3)
        }
        // Heights stacked at the right of the front view.
        // Heights stacked at the right of the front view: numbers only (spread apart where the
        // layers are thin, with a leader), what they are in a legend under the view.
        let hx = F(s.length, 0).x + 5
        var lastLabelY = -Double.infinity
        var legend: [String] = []
        for (z0, z1, label) in heights.sorted(by: { $0.0 < $1.0 }) where z1 - z0 > 0.5 {
            for z in [z0, z1] { items.append(.line(Vec2(F(s.length, 0).x + 1, F(0, z).y), Vec2(hx + 1.5, F(0, z).y), width: 0.13, dashed: false)) }
            items.append(.line(Vec2(hx, F(0, z0).y), Vec2(hx, F(0, z1).y), width: 0.18, dashed: false))
            for z in [z0, z1] { items.append(.line(Vec2(hx - 1, F(0, z).y - 1), Vec2(hx + 1, F(0, z).y + 1), width: 0.3, dashed: false)) }
            let mid = (F(0, z0).y + F(0, z1).y) / 2
            let ly = max(mid - 1, lastLabelY + 3.2)
            lastLabelY = ly
            if abs(ly - (mid - 1)) > 0.3 { items.append(.line(Vec2(hx + 0.3, mid), Vec2(hx + 2.6, ly + 1), width: 0.13, dashed: false)) }
            items.append(.text(mm(z1 - z0), at: Vec2(hx + 3, ly), size: 2.3, angle: 0, align: .left))
            legend.append("\(mm(z1 - z0)) \(label)")
        }
        let legendY = F(0, -below).y - (s.style == .framed ? 6 : 16)
        items.append(.text("Høyder nedenfra: " + legend.joined(separator: "  ·  "), at: Vec2(front0.x, legendY), size: 2.3, angle: 0, align: .left))

        // Right-hand column: pocket table, parts, notes.
        let cx = o.pageWidth - m - tableW
        items.append(.line(Vec2(cx - 5, titleTop), Vec2(cx - 5, o.pageHeight - m), width: 0.35, dashed: false))
        var y = o.pageHeight - m - 8
        func row(_ cols: [(String, Double)], size: Double = 2.4) {
            for (text, x) in cols { items.append(.text(text, at: Vec2(cx + x, y), size: size, angle: 0, align: .left)) }
            y -= size + 2.2
        }
        func wrapped(_ text: String, width chars: Int, indent: Double = 0, size: Double = 2.3) {
            var line = ""
            for word in text.split(separator: " ") {
                if line.count + word.count + 1 > chars, !line.isEmpty { row([(line, indent)], size: size); line = "" }
                line += line.isEmpty ? String(word) : " " + word
            }
            if !line.isEmpty { row([(line, indent)], size: size) }
        }
        row([("LOMMER", 0)], size: 3.2)
        y -= 1
        let fromText = s.style == .framed ? "midtfeltets venstre ende og fremkant" : "brettets venstre ende og fremkant"
        wrapped("Senter målt fra \(fromText). Dybde fra oversiden.", width: 58)
        y -= 1
        row([("Nr", 0), ("Til", 6), ("x", 24), ("y", 37), ("Dybde", 50)])
        items.append(.line(Vec2(cx, y + 3.4), Vec2(cx + tableW, y + 3.4), width: 0.2, dashed: false))
        for (i, p) in s.pockets.enumerated() {
            let depth = p.holds == .tablet && (s.style == .routed || s.style == .framed) ? mm(s.pocketDepth) : depthText(s)
            row([("\(i + 1)", 0), (p.holds.title, 6), (mm(p.center.x - d.x), 24), (mm(p.center.y - d.y), 37), (depth, 50)])
            y += 1.2
            wrapped(sizeText(p), width: 62, indent: 6, size: 2.1)
            if let lean = p.slotLean {
                wrapped("Sporet freses loddrett; brettet lener seg \(mm(lean))° bakover mot bakkanten av sporet.", width: 62, indent: 6, size: 2.1)
            }
        }
        if s.drainHole > 0 && (s.style == .routed || s.style == .framed || s.style == .laminated) {
            y -= 1
            wrapped("Dreneringshull Ø\(mm(s.drainHole)) tvers gjennom i senter av hver lomme (i sporet: midt i).", width: 58)
        }
        y -= 4
        row([("DELER", 0)], size: 3.2)
        y -= 1
        row([("Del", 0), ("Ant.", 38), ("T × B × L", 50)])
        items.append(.line(Vec2(cx, y + 3.4), Vec2(cx + tableW, y + 3.4), width: 0.2, dashed: false))
        var parts: [(String, Int, String)] = []
        for p in TrayGenerator.mesh(s).parts {
            let size = "\(mm(p.thickness)) × \(mm(p.width)) × \(mm(p.length))"
            let n = p.name.replacingOccurrences(of: #" \d+$"#, with: "", options: .regularExpression)
            if let k = parts.firstIndex(where: { $0.0 == n && $0.2 == size }) { parts[k].1 += 1 } else { parts.append((n, 1, size)) }
        }
        for p in parts { row([(p.0, 0), ("\(p.1)", 38), (p.2, 50)]) }
        row([("Gummiknott Ø\(mm(s.bumperDiameter))", 0), ("\(s.bumpers.count)", 38), ("selvklebende", 50)])
        y -= 4
        row([("MERKNADER", 0)], size: 3.2)
        y -= 1
        var notes = ["Materiale: \(s.material). Alle mål i mm.", "Kantfres r\(mm(s.edgeRadius)) på over- og underkant."]
        if s.style != .framed {
            notes.append("Stopplistene skal stå like innenfor karets åpning: ytterkant til ytterkant \(mm(s.stopSpan)). Skrus i avlange hull, lim kun midt på.")
        } else {
            notes.append("Endestykkene henger \(mm(s.endDrop)) ned utenfor karkanten. Midtfeltet i not/fjær mot rammelistene.")
        }
        if s.style == .slatted || s.style == .gallery {
            for (i, st) in s.holderStrips.enumerated() {
                notes.append("Holderlist \(i + 1): x \(mm(st.x0))–\(mm(st.x1)), y \(mm(st.y0))–\(mm(st.y1)) på brettet; hullene bores med brettet som mål og stripa klemt på plass.")
            }
        }
        notes.append("Prøv mål på glass og bokser før fresing: lommene har 5–10 mm klaring.")
        for n in notes { wrapped("– " + n, width: 58) }

        scaleBar(&items, at: Vec2(cx - 15 - 200 / scale - 30, titleTop + 8), scale: scale)
        SheetDecor.frame(&items, width: o.pageWidth, height: o.pageHeight, margin: m, project: o.projectName,
                         title: name.contains(s.style.title) ? "Verkstedtegning \(name)" : "Verkstedtegning \(name) – \(s.style.title)", scaleText: "Målestokk 1:\(mm(scale)) på A3", date: o.date, sheetNumber: "B\(number)")
        return DrawingPage(width: o.pageWidth, height: o.pageHeight, title: "Verkstedtegning \(name)", items: items)
    }
}
