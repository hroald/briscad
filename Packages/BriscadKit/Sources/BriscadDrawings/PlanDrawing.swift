import BriscadCore
import BriscadGeometry
import BriscadModel
import BriscadParametric
import Foundation

/// Floor plans: walls cut at 1.2 m with door swings and windows, stairs, voids, room
/// labels, exterior dimensions and a title block. One page per level.
public enum PlanDrawing {
    public struct Options: Sendable {
        public var projectName: String = "Briscad"
        public var scale: Double? = nil         // nil = pick 1:50 / 1:100 / 1:200 to fit
        public var pageWidth: Double = DrawingPage.a3Landscape.width
        public var pageHeight: Double = DrawingPage.a3Landscape.height
        public var margin: Double = 15
        public var showDimensions = true
        public var showRoomLabels = true
        public var date: Date = Date()
        public init() {}
    }

    public static func pages(for model: Model, options: Options = Options()) -> [DrawingPage] {
        let rooms = model.detectRooms()
        return model.settings.sortedLevels.map { level in
            page(for: model, level: level, rooms: rooms.filter { abs($0.z - level.elevation) <= 50 }, options: options)
        }
    }

    public static func page(for model: Model, level: Level, rooms: [DetectedRoom], options: Options) -> DrawingPage {
        let o = options
        let titleBlockHeight = 30.0
        var items: [DrawingItem] = []

        // Collect what sits on this level, in world XY.
        struct WallPlan { var spec: WallSpec; var t: Transform; var name: String }
        var walls: [WallPlan] = []
        var stairs: [(StairSpec, Transform)] = []
        var arriving: [(StairSpec, Transform)] = []
        var slabs: [(SlabSpec, Transform)] = []
        for e in model.allEntities {
            let t = model.worldTransform(of: e.id)
            if let w = e.content.wall, abs(t.apply(toPoint: Vec3(0, 0, w.baseZ)).z - level.elevation) <= 50 { walls.append(WallPlan(spec: w, t: t, name: e.name)) }
            if let s = e.content.stair {
                let z = t.apply(toPoint: Vec3(0, 0, s.baseZ)).z
                if abs(z - level.elevation) <= 50 { stairs.append((s, t)) }
                else if abs(z + s.totalRise - level.elevation) <= 50 { arriving.append((s, t)) }
            }
            if let s = e.content.slab, abs(t.apply(toPoint: Vec3(0, 0, s.topZ)).z - level.elevation) <= 50 { slabs.append((s, t)) }
        }
        func w2(_ t: Transform, _ p: Vec2, _ z: Double) -> Vec2 { t.apply(toPoint: Vec3(p.x, p.y, z)).xy }

        // Extent of the drawing in model mm.
        var bounds = BBox.empty
        for w in walls { for p in WallGenerator.generate(w.spec).footprint.outer { let q = w2(w.t, p, w.spec.baseZ); bounds.expand(Vec3(q.x, q.y, 0)) } }
        for (s, t) in slabs { for p in s.outline { let q = w2(t, p, s.topZ); bounds.expand(Vec3(q.x, q.y, 0)) } }
        if bounds.isEmpty { bounds = BBox(min: .zero, max: Vec3(10_000, 10_000, 0)) }
        let dimSpace = o.showDimensions ? 2200.0 : 300.0     // room for two dimension chains
        let extent = bounds.size + Vec3(2 * dimSpace, 2 * dimSpace, 0)
        let drawW = o.pageWidth - 2 * o.margin, drawH = o.pageHeight - 2 * o.margin - titleBlockHeight
        let scale: Double = o.scale ?? [50.0, 100, 200, 500].first { extent.x / $0 <= drawW && extent.y / $0 <= drawH } ?? 500
        let originModel = Vec2(bounds.min.x - dimSpace, bounds.min.y - dimSpace)
        let offset = Vec2(o.margin + (drawW - extent.x / scale) / 2, o.margin + titleBlockHeight + (drawH - extent.y / scale) / 2)
        func P(_ p: Vec2) -> Vec2 { offset + (p - originModel) / scale }
        func L(_ mm: Double) -> Double { mm / scale }

        // Slab voids (openings in this level's floor) as dashed outlines.
        for (s, t) in slabs {
            for hole in s.holes {
                items.append(.polyline(hole.map { P(w2(t, $0, s.topZ)) }, width: 0.25, closed: true, dashed: true))
                let ring = hole.map { w2(t, $0, s.topZ) }
                if let a = ring.first, ring.count >= 3 {
                    let c = ring.reduce(Vec2.zero, +) / Double(ring.count)
                    items.append(.text("ÅPENT", at: P(c), size: 2.5, angle: 0, align: .center))
                    _ = a
                }
            }
        }

        // Walls: footprint filled, openings drawn on top.
        for w in walls {
            let out = WallGenerator.generate(w.spec)
            let fp = Polygon2(outer: out.footprint.outer.map { P(w2(w.t, $0, w.spec.baseZ)) },
                              holes: out.footprint.holes.map { $0.map { P(w2(w.t, $0, w.spec.baseZ)) } })
            items.append(.polygon(fp, fill: w.spec.isExterior ? 0.35 : 0.6, stroke: 0.35))
        }
        for w in walls {
            let spec = w.spec
            let (oL, oR) = spec.faceOffsets
            for op in spec.openings where op.segment < spec.segmentCount {
                let (a, b) = spec.segment(op.segment)
                let dir = (b - a).normalized, n = dir.perpendicular
                let s0 = op.offset, s1 = op.offset + op.width
                let c0 = a + dir * s0, c1 = a + dir * s1
                let l0 = w2(w.t, c0 + n * oL, spec.baseZ), l1 = w2(w.t, c1 + n * oL, spec.baseZ)
                let r0 = w2(w.t, c0 + n * oR, spec.baseZ), r1 = w2(w.t, c1 + n * oR, spec.baseZ)
                // White out the wall at the opening.
                items.append(.polygon(Polygon2(outer: [P(l0), P(l1), P(r1), P(r0)]), fill: 1, stroke: 0))
                items.append(.line(P(l0), P(r0), width: 0.35, dashed: false))
                items.append(.line(P(l1), P(r1), width: 0.35, dashed: false))
                switch op.kind {
                case .window:
                    // Two glass lines through the opening.
                    let m0 = (l0 + r0) * 0.5, m1 = (l1 + r1) * 0.5
                    let nw = w2(w.t, c0 + n * (oL * 0.3 + oR * 0.7), spec.baseZ) - w2(w.t, c0 + n * (oL * 0.7 + oR * 0.3), spec.baseZ)
                    items.append(.line(P(m0 + nw * 0.5), P(m1 + nw * 0.5), width: 0.18, dashed: false))
                    items.append(.line(P(m0 - nw * 0.5), P(m1 - nw * 0.5), width: 0.18, dashed: false))
                    _ = nw
                case .door:
                    // Leaf hinged at s0 or s1, swinging to the left or right face.
                    let hingeLocal = op.hinge == .left ? c0 : c1
                    let swingSide = op.opensToLeft ? oL : oR
                    let hingeW = w2(w.t, hingeLocal + n * swingSide, spec.baseZ)
                    let otherW = w2(w.t, (op.hinge == .left ? c1 : c0) + n * swingSide, spec.baseZ)
                    let along = (otherW - hingeW)
                    let outward = w2(w.t, hingeLocal + n * (swingSide + (op.opensToLeft ? 1 : -1) * 100), spec.baseZ) - hingeW
                    let leafEnd = hingeW + outward.normalized * op.width
                    items.append(.line(P(hingeW), P(leafEnd), width: 0.25, dashed: false))
                    let startAngle = atan2(outward.y, outward.x)
                    let endAngle = atan2(along.y, along.x)
                    items.append(.arc(center: P(hingeW), radius: L(op.width), start: startAngle, end: endAngle, width: 0.18))
                case .opening:
                    break
                }
            }
        }

        // Stairs: treads, landing, walking line with arrow.
        for (s, t) in stairs {
            let out = StairGenerator.generate(s)
            let sol = out.solution
            for poly in out.footprint {
                items.append(.polyline(poly.outer.map { P(w2(t, $0, s.baseZ)) }, width: 0.25, closed: true))
            }
            // Tread lines on each flight.
            var frameOrigin = s.origin
            var dir = Vec2(cos(s.direction), sin(s.direction))
            var walk: [Vec2] = []
            for (fi, steps) in sol.flightSteps.enumerated() {
                let left = dir.perpendicular
                for i in 0...steps {
                    let u = Double(i) * sol.going
                    let p0 = frameOrigin + dir * u, p1 = p0 + left * s.width
                    items.append(.line(P(w2(t, p0, s.baseZ)), P(w2(t, p1, s.baseZ)), width: 0.18, dashed: false))
                }
                walk.append(frameOrigin + left * s.width / 2)
                let end = frameOrigin + dir * (Double(steps) * sol.going)
                walk.append(end + left * s.width / 2)
                if fi == 0, s.kind != .straight {
                    // Through the landing (or winders) then turn.
                    let depth = s.width
                    let turnLeft = s.turnsLeft
                    if s.kind == .uShaped {
                        let newOrigin = turnLeft ? end + left * (2 * s.width) : end - left * s.width
                        walk.append(end + dir * depth / 2 + left * s.width / 2)
                        walk.append(end + dir * depth / 2 + left * (turnLeft ? 1.5 * s.width : -0.5 * s.width))
                        frameOrigin = newOrigin
                        dir = -dir
                    } else {
                        walk.append(end + dir * depth / 2 + left * s.width / 2)
                        frameOrigin = turnLeft ? end + dir * depth + left * s.width : end
                        dir = turnLeft ? left : -left
                    }
                }
            }
            let walkP = walk.map { P(w2(t, $0, s.baseZ)) }
            items.append(.polyline(walkP, width: 0.18, closed: false))
            if walkP.count >= 2 {
                let a = walkP[walkP.count - 2], b = walkP[walkP.count - 1]
                let d = (b - a).normalized, nrm = d.perpendicular
                items.append(.polyline([b - d * 2 + nrm * 1, b, b - d * 2 - nrm * 1], width: 0.18, closed: false))
                items.append(.text("OPP", at: walkP[0] + Vec2(0, 1.5), size: 2, angle: 0, align: .center))
            }
        }

        // Stairs arriving from the level below: dashed outline and treads.
        for (s, t) in arriving {
            let out = StairGenerator.generate(s)
            for poly in out.footprint {
                items.append(.polyline(poly.outer.map { P(w2(t, $0, s.baseZ)) }, width: 0.18, closed: true, dashed: true))
            }
            var frameOrigin = s.origin
            var dir = Vec2(cos(s.direction), sin(s.direction))
            for (fi, steps) in out.solution.flightSteps.enumerated() {
                let left = dir.perpendicular
                for i in 0...steps {
                    let p0 = frameOrigin + dir * (Double(i) * out.solution.going)
                    items.append(.line(P(w2(t, p0, s.baseZ)), P(w2(t, p0 + left * s.width, s.baseZ)), width: 0.13, dashed: true))
                }
                let end = frameOrigin + dir * (Double(steps) * out.solution.going)
                if fi == 0, s.kind != .straight {
                    if s.kind == .uShaped { frameOrigin = s.turnsLeft ? end + left * (2 * s.width) : end - left * s.width; dir = -dir }
                    else { frameOrigin = s.turnsLeft ? end + dir * s.width + left * s.width : end; dir = s.turnsLeft ? left : -left }
                }
            }
            if let c = out.footprint.first?.outer.first {
                items.append(.text("TRAPP FRA ETG. UNDER", at: P(w2(t, c, s.baseZ)) + Vec2(0, -3), size: 1.8, angle: 0, align: .left))
            }
        }

        // Furniture and cabinets on this level: thin outlines (wall cabinets dashed).
        for e in model.allEntities {
            let t = model.worldTransform(of: e.id)
            var ring: [Vec2]? = nil
            var dashed = false
            if let c = e.content.cabinet {
                let z = t.apply(toPoint: Vec3(0, 0, c.baseZ)).z
                guard abs(z - level.elevation) <= 50 else { continue }
                ring = c.footprint.outer.map { t.apply(toPoint: Vec3($0.x, $0.y, 0)).xy }
                dashed = c.kind == .wall
            } else if case .box(let size) = e.content {
                let z = t.apply(toPoint: .zero).z
                guard z >= level.elevation - 50, z < level.elevation + 2500 else { continue }
                ring = [Vec2(0, 0), Vec2(size.x, 0), Vec2(size.x, size.y), Vec2(0, size.y)].map { t.apply(toPoint: Vec3($0.x, $0.y, 0)).xy }
            }
            if let d = e.content.duct {
                // Duct runs at this level (between the floor and the next): outlines for
                // horizontal runs, a circle for a riser; dashed when insulated.
                let w = model.worldTransform(of: e.id)
                let pts = d.path.map { w.apply(toPoint: $0) }
                let r = d.diameter / 2
                for i in 1..<max(1, pts.count) {
                    let a = pts[i - 1], b = pts[i]
                    guard min(a.z, b.z) >= level.elevation - 50, max(a.z, b.z) < level.elevation + 2900 else { continue }
                    let h = Vec2(b.x - a.x, b.y - a.y)
                    if h.length < 1 {
                        let ring = (0..<16).map { k -> Vec2 in let t = 2 * Double.pi * Double(k) / 16; return P(Vec2(a.x + r * cos(t), a.y + r * sin(t))) }
                        items.append(.polyline(ring, width: 0.13, closed: true, dashed: false))
                    } else {
                        let n = h.normalized.perpendicular * r
                        for s in [-1.0, 1.0] { items.append(.line(P(a.xy + n * s), P(b.xy + n * s), width: 0.13, dashed: d.system.isInsulated)) }
                    }
                }
                continue
            }
            if let tm = e.content.airTerminal {
                let p = model.worldTransform(of: e.id).apply(toPoint: .zero)
                guard p.z >= level.elevation - 50, p.z < level.elevation + 2900 else { continue }
                let R = tm.diameter / 2 + 50
                let ring = (0..<16).map { k -> Vec2 in let t = 2 * Double.pi * Double(k) / 16; return P(Vec2(p.x + R * cos(t), p.y + R * sin(t))) }
                items.append(.polyline(ring, width: 0.18, closed: true, dashed: false))
                items.append(.text(tm.airflow > 0 ? "\(tm.role == .supply ? "T" : "A") \(Int(tm.airflow))" : (tm.role == .supply ? "Uteluft" : "Avkast"), at: P(Vec2(p.x, p.y - R - 250)), size: 1.8, angle: 0, align: .center))
                continue
            }
            if let q = e.content.equipment {
                let t = model.worldTransform(of: e.id)
                let z = t.apply(toPoint: .zero).z
                guard z >= level.elevation - 50, z < level.elevation + 2500, q.kind != .roofHood else { continue }
                let ring: [Vec2]
                if q.kind.isRound {
                    let c = Vec2(q.width / 2, q.width / 2)
                    ring = (0..<16).map { k in let a = 2 * Double.pi * Double(k) / 16; return c + Vec2(cos(a), sin(a)) * (q.width / 2) }
                } else {
                    ring = [Vec2(0, 0), Vec2(q.width, 0), Vec2(q.width, q.depth), Vec2(0, q.depth)]
                }
                let w = ring.map { t.apply(toPoint: Vec3($0.x, $0.y, 0)).xy }
                items.append(.polyline(w.map(P), width: 0.18, closed: true, dashed: q.baseZ > 900))
                let c = w.reduce(Vec2.zero, +) / Double(w.count)
                items.append(.text(q.label, at: P(c), size: 1.6, angle: 0, align: .center))
                continue
            }
            if let s = e.content.sanitary {
                let z = t.apply(toPoint: .zero).z
                guard z >= level.elevation - 50, z < level.elevation + 2500 else { continue }
                for r in s.planRings { items.append(.polyline(r.map { P(t.apply(toPoint: Vec3($0.x, $0.y, 0)).xy) }, width: 0.18, closed: true, dashed: false)) }
            }
            if let f = e.content.fireplace {
                let z = t.apply(toPoint: .zero).z
                guard z >= level.elevation - 50, z < level.elevation + 2000 else { continue }
                for r in f.planRings { items.append(.polyline(r.map { P(t.apply(toPoint: Vec3($0.x, $0.y, 0)).xy) }, width: 0.18, closed: true, dashed: false)) }
            }
            // Furniture (when its tag is shown): thin outlines like the architect's plans.
            if let f = e.content.furniture, model.isVisible(e.id), f.kind != .tv {
                let z = t.apply(toPoint: .zero).z
                guard z >= level.elevation - 50, z < level.elevation + 2000 else { continue }
                for r in f.planRings { items.append(.polyline(r.map { P(t.apply(toPoint: Vec3($0.x, $0.y, 0)).xy) }, width: 0.13, closed: true, dashed: false)) }
            }
            if let ring { items.append(.polyline(ring.map(P), width: 0.18, closed: true, dashed: dashed)) }
        }

        // User dimensions on this level.
        for e in model.allEntities {
            guard let dim = e.content.dimension else { continue }
            let t = model.worldTransform(of: e.id)
            let a = t.apply(toPoint: dim.from), b = t.apply(toPoint: dim.to)
            guard abs(a.z - level.elevation) < 3000, a.z >= level.elevation - 50 else { continue }
            let la = t.apply(toPoint: dim.lineFrom), lb = t.apply(toPoint: dim.lineTo)
            items.append(.line(P(a.xy), P(la.xy), width: 0.13, dashed: false))
            items.append(.line(P(b.xy), P(lb.xy), width: 0.13, dashed: false))
            items.append(.line(P(la.xy), P(lb.xy), width: 0.18, dashed: false))
            let mid = P((la.xy + lb.xy) * 0.5)
            let dir = (lb.xy - la.xy)
            let angle = atan2(dir.y, dir.x)
            let upright = abs(angle) > .pi / 2 ? angle + .pi : angle
            items.append(.text("\(Int(dim.length.rounded()))", at: mid + Vec2(-sin(upright), cos(upright)) * 1.2, size: 2.4, angle: upright, align: .center))
        }

        // Room labels.
        if o.showRoomLabels {
            for r in rooms {
                let ann = model.settings.annotation(for: r.polygon, z: r.z)
                let p = P(r.labelPoint)
                items.append(.text((ann?.name ?? "Rom \(r.id + 1)").uppercased(), at: p + Vec2(0, 1.6), size: 2.8, angle: 0, align: .center))
                items.append(.text(String(format: "%.2f m²", r.areaSquareMetres), at: p - Vec2(0, 2.2), size: 2.2, angle: 0, align: .center))
            }
        }

        // Dimensions: overall and opening chains along each exterior wall.
        if o.showDimensions {
            for w in walls where w.spec.isExterior {
                let spec = w.spec
                let (oL, oR) = spec.faceOffsets
                for i in 0..<spec.segmentCount {
                    let (a, b) = spec.segment(i)
                    let dir = (b - a).normalized, n = dir.perpendicular
                    let len = spec.segmentLength(i)
                    // Outer face is the side away from the building centre.
                    let centre = Vec2(bounds.center.x, bounds.center.y)
                    let mid = w2(w.t, (a + b) * 0.5, spec.baseZ)
                    let nW = (w2(w.t, (a + b) * 0.5 + n * 100, spec.baseZ) - mid).normalized
                    let outwardSign: Double = nW.dot(mid - centre) >= 0 ? 1 : -1
                    let faceOff = outwardSign > 0 ? oL : oR
                    let outerA = w2(w.t, a + n * faceOff, spec.baseZ), outerB = w2(w.t, b + n * faceOff, spec.baseZ)
                    let outDir = nW * outwardSign
                    // Chain of opening edges along the segment.
                    // Chain from outer corner to outer corner (the centreline is `ext` inside each corner).
                    let ext = spec.thickness / 2
                    var stops: [(Double, String)] = [(-ext, "")]
                    let ops = spec.openings.filter { $0.segment == i }.sorted { $0.offset < $1.offset }
                    for op in ops {
                        stops.append((op.offset, ""))
                        stops.append((op.offset + op.width, "\(Int(op.width.rounded()))/\(Int(op.height.rounded()))"))
                    }
                    stops.append((len + ext, ""))
                    func along(_ s: Double) -> Vec2 { outerA + (outerB - outerA).normalized * s }
                    let chainLine = outDir * 900, overall = outDir * 1600
                    if !ops.isEmpty {
                        dimension(&items, from: along(-ext), to: along(len + ext), offset: chainLine, P: P, L: L, text: nil, stops: stops.map { ($0.0 + ext, $0.1) })
                    }
                    dimension(&items, from: along(-ext), to: along(len + ext), offset: overall, P: P, L: L, text: nil, stops: [(0, ""), (len + 2 * ext, "")])
                }
            }
        }

        // Text notes on this level.
        for e in model.allEntities {
            guard let t = e.content.text else { continue }
            let w = model.worldTransform(of: e.id).apply(toPoint: t.position)
            guard w.z >= level.elevation - 50, w.z < level.elevation + max(level.height, 2400) else { continue }
            items.append(.text(t.text, at: P(Vec2(w.x, w.y)), size: t.paperHeight, angle: 0, align: .center))
        }

        // Frame, title block, north arrow.
        let pw = o.pageWidth, ph = o.pageHeight, m = o.margin
        items.append(.polyline([Vec2(m, m), Vec2(pw - m, m), Vec2(pw - m, ph - m), Vec2(m, ph - m)], width: 0.5, closed: true))
        items.append(.line(Vec2(m, m + titleBlockHeight), Vec2(pw - m, m + titleBlockHeight), width: 0.5, dashed: false))
        let f = DateFormatter(); f.dateFormat = "dd.MM.yyyy"
        let net = rooms.reduce(0) { $0 + $1.areaSquareMetres }
        items.append(.text(o.projectName, at: Vec2(m + 5, m + 20), size: 5, angle: 0, align: .left))
        items.append(.text("Plan \(level.name)", at: Vec2(m + 5, m + 11), size: 4, angle: 0, align: .left))
        items.append(.text("Målestokk 1:\(Int(scale))  ·  \(f.string(from: o.date))  ·  Netto gulvareal \(String(format: "%.1f", net)) m²  ·  \(rooms.count) rom", at: Vec2(m + 5, m + 4), size: 2.8, angle: 0, align: .left))
        items.append(.text("Briscad – utkast, ikke for søknad uten kontroll", at: Vec2(pw - m - 5, m + 4), size: 2.5, angle: 0, align: .right))
        SheetDecor.northArrow(&items, at: Vec2(pw - m - 15, ph - m - 18), angle: -(model.settings.northAngle))
        SheetDecor.scaleBar(&items, at: Vec2(pw - m - 75, m + 12), scale: scale)

        return DrawingPage(width: pw, height: ph, title: "Plan \(level.name)", items: items)
    }

    /// Dimension line with ticks and texts between stops (model mm along the line).
    static func dimension(_ items: inout [DrawingItem], from a: Vec2, to b: Vec2, offset: Vec2,
                          P: (Vec2) -> Vec2, L: (Double) -> Double, text: String?, stops: [(Double, String)]) {
        let dir = (b - a).normalized
        let lineA = a + offset, lineB = b + offset
        items.append(.line(P(lineA), P(lineB), width: 0.18, dashed: false))
        let tick = dir.perpendicular
        let sorted = stops.sorted { $0.0 < $1.0 }
        for (s, _) in sorted {
            let p = a + dir * s
            // Extension line from the wall to the dimension line and a 45° tick.
            items.append(.line(P(p + offset.normalized * 200), P(p + offset + offset.normalized * 300), width: 0.13, dashed: false))
            let t = P(p + offset)
            items.append(.line(t + (dir + tick).normalized * 1.2, t - (dir + tick).normalized * 1.2, width: 0.3, dashed: false))
        }
        for i in 0..<(sorted.count - 1) {
            let s0 = sorted[i].0, s1 = sorted[i + 1].0
            guard s1 - s0 > 1 else { continue }
            let mid = a + dir * ((s0 + s1) / 2) + offset
            let label = "\(Int((s1 - s0).rounded()))"
            let angle = atan2(dir.y, dir.x)
            let upright = abs(angle) > .pi / 2 ? angle + .pi : angle
            let up = Vec2(-sin(upright), cos(upright))
            items.append(.text(label, at: P(mid) + up * 1.2, size: 2.4, angle: upright, align: .center))
            if !sorted[i + 1].1.isEmpty {
                items.append(.text(sorted[i + 1].1, at: P(mid) - up * 3.0, size: 2.0, angle: upright, align: .center))
            }
        }
    }
}
