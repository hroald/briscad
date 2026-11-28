import BriscadCore
import BriscadGeometry
import BriscadModel
import BriscadParametric
import BriscadRender
import Foundation

/// Drawing plane from a snap: the face under it, else the active floor.
@MainActor
func drawingPlane(_ snap: Snap, _ env: ToolEnvironment) -> (plane: Plane, u: Vec3, v: Vec3) {
    var normal = Vec3.unitZ
    if let hit = snap.hit, hit.kind == .face, let f = hit.face, let g = env.model[hit.entity]?.geometry, g.faces[f] != nil {
        normal = env.model.worldTransform(of: hit.entity).apply(toNormal: g.plane(of: f).normal).normalized
    }
    let plane = Plane(origin: snap.point, normal: normal)
    let u = abs(normal.z) > 0.9 ? Vec3.unitX : Vec3.unitZ.cross(normal).normalized
    return (plane, u, normal.cross(u).normalized)
}

private let ink = SIMD4<Float>(0.1, 0.1, 0.1, 1)

@MainActor
private func addLoop(_ env: ToolEnvironment, _ pts: [Vec3], name: String) {
    let local = pts.map { env.toLocal($0) }
    let ctx = env.context
    env.document.perform(name) { tx in tx.modifyGeometry(ctx) { $0.addPolygon(local) } }
}

@MainActor
private func addPath(_ env: ToolEnvironment, _ pts: [Vec3], name: String) {
    let local = pts.map { env.toLocal($0) }
    let ctx = env.context
    env.document.perform(name) { tx in tx.modifyGeometry(ctx) { g in for i in 0..<(local.count - 1) { g.addLine(from: local[i], to: local[i + 1]) } } }
}

// MARK: - Circle and polygon

/// Circle (C) and regular polygon (G): click the centre, then a point on the rim; type a
/// radius, or "8s" for the number of sides.
@MainActor
public final class CircleTool: Tool {
    public let id: ToolID
    private var centre: Vec3?
    private var frame: (plane: Plane, u: Vec3, v: Vec3)?
    private var rim: Vec3?
    public init(polygon: Bool = false) { id = polygon ? .polygon : .circle }

    private func sides(_ env: ToolEnvironment) -> Int { id == .circle ? env.defaults.circleSegments : env.defaults.polygonSides }

    public func activate(_ env: ToolEnvironment) { env.status = "Klikk sentrum. Skriv f.eks. «\(sides(env))s» for antall sider." }
    public func deactivate(_ env: ToolEnvironment) { centre = nil }

    func points(_ c: Vec3, _ r: Vec3, _ env: ToolEnvironment) -> [Vec3] {
        guard let f = frame else { return [] }
        let d = r - c
        let radius = (d - f.plane.normal * d.dot(f.plane.normal)).length
        let start = atan2(d.dot(f.v), d.dot(f.u))
        let n = sides(env)
        return (0..<n).map { k in
            let t = start + Double(k) / Double(n) * 2 * .pi
            return c + f.u * (cos(t) * radius) + f.v * (sin(t) * radius)
        }
    }

    public func handle(_ event: ToolEvent, _ env: ToolEnvironment) {
        switch event {
        case .move(let input), .drag(let input):
            let snap = Inference.snap(input, in: env, anchor: centre, plane: frame?.plane)
            if let c = centre, let f = frame {
                rim = f.plane.project(snap.point)
                let pts = points(c, rim!, env)
                env.setOverlay { o in
                    env.drawSnap(snap, into: &o)
                    for i in pts.indices { o.lines.append(RenderOverlay.Line(pts[i], pts[(i + 1) % pts.count], color: ink, width: 2)) }
                    o.lines.append(RenderOverlay.Line(c, rim!, color: SIMD4(0.4, 0.4, 0.4, 0.8), width: 1))
                }
                env.valueHint = "Radius " + LengthFormatter.string(c.distance(to: rim!))
            } else {
                env.setOverlay { env.drawSnap(snap, into: &$0) }
                env.valueHint = snap.label
            }
        case .up(let input):
            let snap = Inference.snap(input, in: env, anchor: centre, plane: frame?.plane)
            if let c = centre, let f = frame {
                finish(env, c, f.plane.project(snap.point))
            } else {
                centre = snap.point
                frame = drawingPlane(snap, env)
                env.status = "Klikk et punkt på omkretsen, eller skriv radius."
            }
        case .typed(let text):
            let t = text.trimmingCharacters(in: .whitespaces).lowercased()
            if t.hasSuffix("s"), let n = Int(t.dropLast()), n >= 3, n <= 200 {
                if id == .circle { env.defaults.circleSegments = n } else { env.defaults.polygonSides = n }
                env.status = "\(n) sider."
                return
            }
            guard let c = centre, let f = frame, let r = LengthFormatter.parse(text) else { return }
            let dir = rim.map { ($0 - c).isZeroLength ? f.u : ($0 - c).normalized } ?? f.u
            finish(env, c, c + dir * r)
        case .key(.escape, _):
            centre = nil; frame = nil
            env.clearOverlay()
        default: break
        }
    }

    private func finish(_ env: ToolEnvironment, _ c: Vec3, _ r: Vec3) {
        guard c.distance(to: r) > Tolerance.length else { return }
        addLoop(env, points(c, r, env), name: id == .circle ? "Sirkel" : "Mangekant")
        centre = nil; frame = nil; rim = nil
        env.clearOverlay()
        env.status = "Klikk sentrum."
    }
}

// MARK: - Arc

/// Two-point arc (A): click start and end, then the bulge; type the bulge (sagitta).
@MainActor
public final class ArcTool: Tool {
    public let id = ToolID.arc
    private var a: Vec3?, b: Vec3?
    private var frame: (plane: Plane, u: Vec3, v: Vec3)?
    private var bulge = 0.0
    public init() {}
    public func activate(_ env: ToolEnvironment) { env.status = "Klikk startpunktet for buen." }
    public func deactivate(_ env: ToolEnvironment) { a = nil; b = nil }

    private func points(_ s: Double) -> [Vec3] {
        guard let a, let b, let f = frame else { return [] }
        func p2(_ p: Vec3) -> Vec2 { Vec2((p - a).dot(f.u), (p - a).dot(f.v)) }
        return PolygonOffset.arc(from: p2(a), to: p2(b), sagitta: s, segments: 16).map { a + f.u * $0.x + f.v * $0.y }
    }

    private func sagitta(at p: Vec3) -> Double {
        guard let a, let b, let f = frame else { return 0 }
        let ab = b - a
        let left = f.plane.normal.cross(ab).normalized
        return (p - (a + b) * 0.5).dot(left)
    }

    public func handle(_ event: ToolEvent, _ env: ToolEnvironment) {
        switch event {
        case .move(let input), .drag(let input):
            let snap = Inference.snap(input, in: env, anchor: b ?? a, plane: frame?.plane)
            env.setOverlay { o in
                env.drawSnap(snap, into: &o)
                if let a, b == nil { o.lines.append(RenderOverlay.Line(a, snap.point, color: ink, width: 1)) }
            }
            if b != nil, let f = frame {
                bulge = sagitta(at: f.plane.project(snap.point))
                let pts = points(bulge)
                env.setOverlay { o in
                    env.drawSnap(snap, into: &o)
                    for i in 0..<(pts.count - 1) { o.lines.append(RenderOverlay.Line(pts[i], pts[i + 1], color: ink, width: 2)) }
                }
                env.valueHint = "Bue " + LengthFormatter.string(abs(bulge))
            }
        case .up(let input):
            let snap = Inference.snap(input, in: env, anchor: b ?? a, plane: frame?.plane)
            if a == nil { a = snap.point; frame = drawingPlane(snap, env); env.status = "Klikk sluttpunktet." }
            else if b == nil { b = frame!.plane.project(snap.point); env.status = "Dra ut buen og klikk, eller skriv buehøyden." }
            else { commit(env) }
        case .typed(let text):
            guard b != nil, let s = LengthFormatter.parse(text) else { return }
            bulge = bulge < 0 ? -s : s
            commit(env)
        case .key(.escape, _):
            a = nil; b = nil; env.clearOverlay()
        default: break
        }
    }

    private func commit(_ env: ToolEnvironment) {
        let pts = points(bulge)
        if pts.count >= 2 { addPath(env, pts, name: "Bue") }
        a = nil; b = nil; frame = nil
        env.clearOverlay()
        env.status = "Klikk startpunktet for buen."
    }
}

// MARK: - Offset

/// Offset (F): click a face, move in or out, click or type the distance; a copy of the
/// face's outline is drawn on it at that distance.
@MainActor
public final class OffsetTool: Tool {
    public let id = ToolID.offset
    private var face: (entity: EntityID, face: SketchMesh.FaceID)?
    private var distance = 0.0
    public init() {}
    public func activate(_ env: ToolEnvironment) { env.status = "Klikk en flate som skal forskyves." }
    public func deactivate(_ env: ToolEnvironment) { face = nil }

    private func ring(_ env: ToolEnvironment, _ d: Double) -> [Vec3]? {
        guard let f = face, let e = env.model[f.entity], e.geometry.faces[f.face] != nil else { return nil }
        let (plane, poly) = e.geometry.polygon(of: f.face)
        let world = env.model.worldTransform(of: f.entity)
        return PolygonOffset.offset(poly.outer, by: d).map { world.apply(toPoint: plane.to3D($0)) }
    }

    public func handle(_ event: ToolEvent, _ env: ToolEnvironment) {
        switch event {
        case .move(let input), .drag(let input):
            guard let f = face, let e = env.model[f.entity] else {
                if let hit = Picker.pick(input, in: env), hit.kind == .face, let fid = hit.face {
                    env.setOverlay { o in o.faceHighlights.append(.init(entity: hit.entity, face: fid, color: SIMD4(0.0, 0.45, 1.0, 0.25))) }
                } else { env.clearOverlay() }
                return
            }
            let (plane, poly) = e.geometry.polygon(of: f.face)
            let world = env.model.worldTransform(of: f.entity)
            let wp = Plane(origin: world.apply(toPoint: plane.origin), normal: world.apply(toNormal: plane.normal).normalized)
            guard let t = wp.intersect(input.ray) else { return }
            let p = world.inverse.apply(toPoint: input.ray.point(at: t))
            let q = plane.to2D(p)
            // Signed distance to the outline: positive inside.
            let d = poly.distanceToBoundary(q)
            distance = poly.contains(q) ? d : -d
            if let r = ring(env, distance) {
                env.setOverlay { o in for i in r.indices { o.lines.append(RenderOverlay.Line(r[i], r[(i + 1) % r.count], color: ink, width: 2)) } }
            }
            env.valueHint = "Forskyv " + LengthFormatter.string(distance)
        case .up(let input):
            if face == nil {
                if let hit = Picker.pick(input, in: env), hit.kind == .face, let fid = hit.face {
                    face = (hit.entity, fid)
                    env.status = "Flytt musen innover eller utover og klikk, eller skriv en avstand."
                }
            } else { commit(env) }
        case .typed(let text):
            guard face != nil, let d = LengthFormatter.parse(text) else { return }
            distance = distance < 0 ? -d : d
            commit(env)
        case .key(.escape, _):
            face = nil; env.clearOverlay()
        default: break
        }
    }

    private func commit(_ env: ToolEnvironment) {
        guard let f = face, abs(distance) > Tolerance.length, let r = ring(env, distance) else { return }
        let local = r.map { env.model.worldTransform(of: f.entity).inverse.apply(toPoint: $0) }
        env.document.perform("Forskyv") { tx in tx.modifyGeometry(f.entity) { $0.addPolygon(local) } }
        face = nil
        env.clearOverlay()
        env.status = "Klikk en flate som skal forskyves."
    }
}

// MARK: - Follow me

/// Follow me (U): click the profile face, then the path: an edge (the chain of edges it is
/// part of) or a face (its outline, closed). The profile is swept along with mitred corners.
@MainActor
public final class FollowMeTool: Tool {
    public let id = ToolID.followMe
    private var profile: (entity: EntityID, face: SketchMesh.FaceID)?
    public init() {}
    public func activate(_ env: ToolEnvironment) { env.status = "Klikk profilflaten (tverrsnittet)." }
    public func deactivate(_ env: ToolEnvironment) { profile = nil }

    public func handle(_ event: ToolEvent, _ env: ToolEnvironment) {
        guard case .up(let input) = event else {
            if case .key(.escape, _) = event { profile = nil; env.clearOverlay() }
            return
        }
        guard let hit = Picker.pick(input, in: env) else { return }
        if profile == nil {
            guard hit.kind == .face, let f = hit.face else { return }
            profile = (hit.entity, f)
            env.setOverlay { o in o.faceHighlights.append(.init(entity: hit.entity, face: f, color: SIMD4(0.0, 0.45, 1.0, 0.3))) }
            env.status = "Klikk banen: en kant (kjeden den er del av) eller en flate (omrisset)."
            return
        }
        guard let p = profile, let g = env.model[p.entity]?.geometry, g.faces[p.face] != nil else { return }
        let world = env.model.worldTransform(of: p.entity)
        var path: [Vec3] = [], closed = false
        if hit.kind == .edge, let e = hit.edge, let hg = env.model[hit.entity]?.geometry {
            let hw = env.model.worldTransform(of: hit.entity)
            (path, closed) = FollowMe.chain(hg, from: e)
            path = path.map { hw.apply(toPoint: $0) }
        } else if hit.kind == .face, let f = hit.face, let hg = env.model[hit.entity]?.geometry {
            let hw = env.model.worldTransform(of: hit.entity)
            path = hg.faces[f]!.outer.map { hw.apply(toPoint: hg.position($0)) }
            closed = true
        }
        guard path.count >= 2 else { return }
        let ring = g.faces[p.face]!.outer.map { world.apply(toPoint: g.position($0)) }
        let quads = FollowMe.sweep(profile: ring, along: path, closed: closed)
        let ctx = env.context
        let toLocal = env.contextTransform.inverse
        env.document.perform("Følg meg") { tx in
            tx.modifyGeometry(ctx) { m in for q in quads { m.addPolygon(q.map { toLocal.apply(toPoint: $0) }) } }
        }
        profile = nil
        env.clearOverlay()
        env.status = "Klikk profilflaten (tverrsnittet)."
    }
}

public enum FollowMe {
    /// The chain of edges through `start`, following vertices with exactly two edges.
    public static func chain(_ g: SketchMesh, from start: SketchMesh.EdgeID) -> ([Vec3], Bool) {
        guard let e0 = g.edges[start] else { return ([], false) }
        func walk(from v: SketchMesh.VertexID, via e: SketchMesh.EdgeID) -> [SketchMesh.VertexID] {
            var out: [SketchMesh.VertexID] = [], cur = v, prev = e
            var seen: Set<SketchMesh.EdgeID> = [e]
            while true {
                let next = g.edges(at: cur).filter { $0 != prev }
                guard g.edges(at: cur).count == 2, let n = next.first, !seen.contains(n), let edge = g.edges[n] else { break }
                seen.insert(n)
                cur = edge.other(cur)
                out.append(cur)
                prev = n
                if cur == e0.a || cur == e0.b { break }
            }
            return out
        }
        let forward = walk(from: e0.b, via: start)
        if let last = forward.last, last == e0.a {
            return (([e0.a, e0.b] + forward.dropLast()).map { g.position($0) }, true)
        }
        let backward = walk(from: e0.a, via: start)
        let ids = backward.reversed() + [e0.a, e0.b] + forward
        return (ids.map { g.position($0) }, false)
    }

    /// Quads sweeping `profile` (world points, at the path's start) along `path`.
    public static func sweep(profile: [Vec3], along path: [Vec3], closed: Bool) -> [[Vec3]] {
        let n = path.count
        guard n >= 2, profile.count >= 3 else { return [] }
        var pts = path
        if closed { pts.append(path[0]) }
        let segs = pts.count - 1
        func dir(_ i: Int) -> Vec3 { (pts[(i + 1)] - pts[i]).normalized }
        var rings: [[Vec3]] = [profile]
        var current = profile
        for i in 0..<segs {
            let d = dir(i)
            let next: Vec3? = i + 1 < segs ? dir(i + 1) : (closed ? dir(0) : nil)
            let m = next.map { (d + $0).normalized } ?? d
            let target = pts[i + 1]
            current = current.map { q in
                let t = (target - q).dot(m) / max(d.dot(m), 1e-9)
                return q + d * t
            }
            rings.append(current)
        }
        var quads: [[Vec3]] = []
        let k = profile.count
        for i in 0..<(rings.count - 1) {
            for j in 0..<k { quads.append([rings[i][j], rings[i][(j + 1) % k], rings[i + 1][(j + 1) % k], rings[i + 1][j]]) }
        }
        if !closed { quads.append(rings.last!) }
        return quads
    }
}

// MARK: - Scale

/// Scale (Y): click a fixed point, then a reference point, then the new position; type a
/// factor. Scales the selected objects uniformly about the fixed point.
@MainActor
public final class ScaleTool: Tool {
    public let id = ToolID.scale
    private var base: Vec3?, reference: Vec3?
    private var factor = 1.0
    public init() {}
    public func activate(_ env: ToolEnvironment) {
        env.status = env.selection.entities.isEmpty ? "Velg objekter først (mellomrom), så skalering." : "Klikk det faste punktet."
    }
    public func deactivate(_ env: ToolEnvironment) { base = nil; reference = nil }

    public func handle(_ event: ToolEvent, _ env: ToolEnvironment) {
        switch event {
        case .move(let input), .drag(let input):
            let snap = Inference.snap(input, in: env, anchor: base)
            env.setOverlay { o in
                env.drawSnap(snap, into: &o)
                if let b = base { o.lines.append(RenderOverlay.Line(b, reference ?? snap.point, color: ink, width: 1)) }
                if let b = base, let r = reference { o.lines.append(RenderOverlay.Line(b, snap.point, color: SIMD4(0.85, 0.3, 0.1, 1), width: 2)); _ = r }
            }
            if let b = base, let r = reference {
                factor = max(0.01, b.distance(to: snap.point) / max(b.distance(to: r), 1e-6))
                env.valueHint = String(format: "Skala %.3f", factor)
            }
        case .up(let input):
            let snap = Inference.snap(input, in: env, anchor: base)
            if env.selection.entities.isEmpty { return }
            if base == nil { base = snap.point; env.status = "Klikk et referansepunkt." }
            else if reference == nil { reference = snap.point; env.status = "Klikk ny plassering for referansepunktet, eller skriv en faktor." }
            else { commit(env) }
        case .typed(let text):
            guard base != nil, let f = Double(text.replacingOccurrences(of: ",", with: ".")), f > 0 else { return }
            factor = f
            commit(env)
        case .key(.escape, _):
            base = nil; reference = nil; env.clearOverlay()
        default: break
        }
    }

    private func commit(_ env: ToolEnvironment) {
        guard let b = base, abs(factor - 1) > 1e-6 else { return }
        let t = Transform.translation(b) * Transform.scale(factor) * Transform.translation(-b)
        Gizmo.apply(t, name: "Skaler", env)
        base = nil; reference = nil
        env.clearOverlay()
        env.status = "Klikk det faste punktet."
    }
}

// MARK: - Protractor

/// Protractor (N): click the centre, a point on the baseline, then the angle; type degrees.
/// Leaves a guide line through the centre at that angle.
@MainActor
public final class ProtractorTool: Tool {
    public let id = ToolID.protractor
    private var centre: Vec3?, baseline: Vec3?
    private var frame: (plane: Plane, u: Vec3, v: Vec3)?
    private var angle = 0.0
    public init() {}
    public func activate(_ env: ToolEnvironment) { env.status = "Klikk sentrum for vinkelen." }
    public func deactivate(_ env: ToolEnvironment) { centre = nil; baseline = nil }

    private func direction(_ a: Double) -> Vec3? {
        guard let c = centre, let b = baseline, let f = frame else { return nil }
        let x = (b - c).normalized, y = f.plane.normal.cross(x).normalized
        return x * cos(a) + y * sin(a)
    }

    public func handle(_ event: ToolEvent, _ env: ToolEnvironment) {
        switch event {
        case .move(let input), .drag(let input):
            let snap = Inference.snap(input, in: env, anchor: centre, plane: frame?.plane)
            if let c = centre, let b = baseline, let f = frame {
                let p = f.plane.project(snap.point)
                let x = (b - c).normalized, y = f.plane.normal.cross(x).normalized
                angle = atan2((p - c).dot(y), (p - c).dot(x))
                let d = direction(angle)!
                env.setOverlay { o in
                    o.lines.append(RenderOverlay.Line(c, b, color: ink, width: 1))
                    o.lines.append(RenderOverlay.Line(c - d * 1e5, c + d * 1e5, color: SIMD4(0.55, 0.35, 0.85, 0.8), width: 1))
                }
                env.valueHint = String(format: "Vinkel %.1f°", angle * 180 / .pi)
            } else {
                env.setOverlay { o in
                    env.drawSnap(snap, into: &o)
                    if let c = centre { o.lines.append(RenderOverlay.Line(c, snap.point, color: ink, width: 1)) }
                }
            }
        case .up(let input):
            let snap = Inference.snap(input, in: env, anchor: centre, plane: frame?.plane)
            if centre == nil { centre = snap.point; frame = drawingPlane(snap, env); env.status = "Klikk et punkt på grunnlinjen." }
            else if baseline == nil { baseline = frame!.plane.project(snap.point); env.status = "Klikk vinkelen, eller skriv grader." }
            else { commit(env) }
        case .typed(let text):
            guard baseline != nil, let deg = Double(text.replacingOccurrences(of: "°", with: "").replacingOccurrences(of: ",", with: ".")) else { return }
            angle = (angle < 0 ? -1 : 1) * deg * .pi / 180
            commit(env)
        case .key(.escape, _):
            centre = nil; baseline = nil; env.clearOverlay()
        default: break
        }
    }

    private func commit(_ env: ToolEnvironment) {
        guard let c = centre, let d = direction(angle) else { return }
        env.document.perform("Hjelpelinje") { tx in tx.modifySettings { $0.guides.append(Guide(point: c, direction: d)) } }
        centre = nil; baseline = nil; frame = nil
        env.clearOverlay()
        env.status = String(format: "Hjelpelinje lagt til (%.1f°). Klikk sentrum for en ny.", angle * 180 / .pi)
    }
}

// MARK: - Text

/// Text (I): click where the note goes, type the text and press Enter.
@MainActor
public final class TextTool: Tool {
    public let id = ToolID.text
    private var point: Vec3?
    public init() {}
    public func activate(_ env: ToolEnvironment) { env.status = "Klikk der teksten skal stå." }
    public func deactivate(_ env: ToolEnvironment) { point = nil }

    public func handle(_ event: ToolEvent, _ env: ToolEnvironment) {
        switch event {
        case .move(let input):
            let snap = Inference.snap(input, in: env)
            env.setOverlay { env.drawSnap(snap, into: &$0) }
        case .up(let input):
            point = Inference.snap(input, in: env).point
            env.status = "Skriv teksten og trykk Enter."
            env.setOverlay { o in o.points.append(RenderOverlay.Point(self.point!, color: ink, size: 8)) }
        case .typed(let text):
            guard let p = point, !text.isEmpty else { return }
            let entity = Entity(name: "Tekst: \(text.prefix(24))", content: .parametric(.text(TextLabelSpec(text: text, position: env.toLocal(p)))))
            let ctx = env.context
            env.document.perform("Tekst") { tx in tx.insert(entity, parent: ctx) }
            point = nil
            env.clearOverlay()
            env.status = "Klikk der teksten skal stå."
        case .key(.escape, _):
            point = nil; env.clearOverlay()
        default: break
        }
    }
}
