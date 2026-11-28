import BriscadCore
import BriscadGeometry
import BriscadModel
import simd

public enum Axis: Sendable, Equatable, CaseIterable {
    case x, y, z
    public var direction: Vec3 {
        switch self { case .x: .unitX; case .y: .unitY; case .z: .unitZ }
    }
}

/// A snapped cursor position with the reason it snapped there.
public struct Snap: Sendable, Equatable {
    public enum Kind: Sendable, Equatable {
        case endpoint, intersection, midpoint, onEdge, onGuide, parallel, perpendicular, onFace, onEntity, axis(Axis), onPlane, ground, free
    }
    public var point: Vec3
    public var kind: Kind
    public var hit: PickHit?
    /// For axis snaps: the anchor the axis line passes through.
    public var anchor: Vec3?
    /// For parallel/perpendicular snaps (and locks): the direction from the anchor.
    public var direction: Vec3? = nil

    public var label: String {
        switch kind {
        case .endpoint: "Endepunkt"
        case .intersection: "Skjæringspunkt"
        case .onGuide: "På hjelpelinje"
        case .parallel: "Parallell med kant"
        case .perpendicular: "Vinkelrett på kant"
        case .midpoint: "Midtpunkt"
        case .onEdge: "På kant"
        case .onFace: "På flate"
        case .onEntity: "På objekt"
        case .axis(.x): "På rød akse"
        case .axis(.y): "På grønn akse"
        case .axis(.z): "På blå akse"
        case .onPlane: "På plan"
        case .ground: "På gulv"
        case .free: ""
        }
    }
}

/// SketchUp-style inference: endpoints, midpoints, edges, faces, axis directions from
/// an anchor, and plane/ground fallbacks.
public enum Inference {
    @MainActor
    public static func snap(
        _ input: ToolInput,
        in env: ToolEnvironment,
        anchor: Vec3? = nil,
        lockedAxis: Axis? = nil,
        plane: Plane? = nil,
        lockedDirection: Vec3? = nil
    ) -> Snap {
        // A locked direction (shift held on a parallel/perpendicular inference) wins.
        if let dir = lockedDirection, let anchor {
            let line = Segment(anchor, anchor + dir)
            if let (s, _) = line.closestParameters(toLine: input.ray) {
                return Snap(point: line.point(at: s), kind: .parallel, hit: nil, anchor: anchor, direction: dir)
            }
        }
        // Locked axis wins over everything.
        if let axis = lockedAxis, let anchor {
            let line = Segment(anchor, anchor + axis.direction)
            if let (s, _) = line.closestParameters(toLine: input.ray) {
                return Snap(point: line.point(at: s), kind: .axis(axis), hit: nil, anchor: anchor)
            }
        }

        let hit = Picker.pick(input, in: env)
        let tol = env.pixelTolerance

        if let hit, hit.kind == .vertex {
            return finish(Snap(point: hit.point, kind: .endpoint, hit: hit, anchor: nil), plane)
        }

        // Line work near the cursor (sketch edges in every context, guides), world space.
        let lines = nearbyLines(input, env: env, radius: tol * 4)
        // Intersections of two of them.
        var bestX: (Double, Vec3)? = nil
        for i in 0..<lines.count {
            for j in (i + 1)..<lines.count {
                let a = lines[i], b = lines[j]
                guard let p = intersection(a, b), let sp = env.project(p) else { continue }
                let d = sp.distance(to: input.screen)
                if d <= tol, bestX == nil || d < bestX!.0 { bestX = (d, p) }
            }
        }
        if let (_, p) = bestX {
            return finish(Snap(point: p, kind: .intersection, hit: hit, anchor: nil), plane)
        }

        // Midtpunkts of context edges.
        if let ctx = env.document.model[env.context] {
            let world = env.document.model.worldTransform(of: env.context)
            var best: (Double, Vec3)? = nil
            for id in ctx.geometry.edges.keys {
                let m = world.apply(toPoint: ctx.geometry.segment(id).midpoint)
                guard let s = env.project(m) else { continue }
                let d = s.distance(to: input.screen)
                if d <= tol, best == nil || d < best!.0 { best = (d, m) }
            }
            if let (_, m) = best {
                return finish(Snap(point: m, kind: .midpoint, hit: hit, anchor: nil), plane)
            }
        }

        if let hit, hit.kind == .edge {
            if let e = hit.edge, let g = env.model[hit.entity]?.geometry, g.edges[e] != nil {
                let seg = g.segment(e), world = env.model.worldTransform(of: hit.entity)
                env.referenceDirection = world.apply(toVector: seg.b - seg.a).normalized
            }
            return finish(Snap(point: hit.point, kind: .onEdge, hit: hit, anchor: nil), plane)
        }
        // On a guide line.
        for l in lines where l.isGuide {
            let line = Segment(l.a, l.b)
            guard let (s, _) = line.closestParameters(toLine: input.ray) else { continue }
            let p = line.point(at: s)
            if let sp = env.project(p), sp.distance(to: input.screen) <= tol {
                return finish(Snap(point: p, kind: .onGuide, hit: hit, anchor: nil), plane)
            }
        }
        // Parallel or perpendicular to the last edge the cursor passed over.
        if let anchor, let ref = env.referenceDirection {
            let perp = (abs(ref.z) > 0.9 ? Vec3.unitX : Vec3.unitZ).cross(ref).normalized
            for (dir, kind) in [(ref, Snap.Kind.parallel), (perp, Snap.Kind.perpendicular)] {
                let line = Segment(anchor, anchor + dir)
                guard let (s, t) = line.closestParameters(toLine: input.ray), t > 0, abs(s) > 1 else { continue }
                let p = line.point(at: s)
                // Skip directions that coincide with an axis: the axis inference covers those.
                if Axis.allCases.contains(where: { abs($0.direction.dot(dir)) > 0.999 }) { continue }
                if let sp = env.project(p), sp.distance(to: input.screen) <= tol {
                    return Snap(point: p, kind: kind, hit: hit, anchor: anchor, direction: dir)
                }
            }
        }

        // Axis directions from the anchor.
        if let anchor {
            var best: (Axis, Double, Vec3)? = nil
            for axis in Axis.allCases {
                let line = Segment(anchor, anchor + axis.direction)
                guard let (s, t) = line.closestParameters(toLine: input.ray), t > 0 else { continue }
                let p = line.point(at: s)
                guard let sp = env.project(p) else { continue }
                let d = sp.distance(to: input.screen)
                if d <= tol, best == nil || d < best!.1 { best = (axis, d, p) }
            }
            if let (axis, _, p) = best {
                return Snap(point: p, kind: .axis(axis), hit: hit, anchor: anchor)
            }
        }

        if let hit, hit.kind == .face {
            return finish(Snap(point: hit.point, kind: .onFace, hit: hit, anchor: nil), plane)
        }
        if let hit, hit.kind == .entity {
            return finish(Snap(point: hit.point, kind: .onEntity, hit: hit, anchor: nil), plane)
        }

        if let plane, let t = plane.intersect(input.ray), t > 0 {
            return Snap(point: input.ray.point(at: t), kind: .onPlane, hit: nil, anchor: nil)
        }
        if let t = env.groundPlane.intersect(input.ray), t > 0 {
            return Snap(point: input.ray.point(at: t), kind: .ground, hit: nil, anchor: nil)
        }
        // Looking away from the ground: use a view-facing plane through the anchor or the camera target.
        let origin = anchor ?? env.camera.target
        let facing = Plane(origin: origin, normal: -input.ray.direction)
        let t = facing.intersect(input.ray) ?? 0
        return Snap(point: input.ray.point(at: max(0, t)), kind: .free, hit: nil, anchor: nil)
    }

    struct WorldLine { var a: Vec3; var b: Vec3; var isGuide: Bool }

    /// Sketch edges (all contexts) and guides passing within `radius` pixels of the cursor.
    @MainActor
    static func nearbyLines(_ input: ToolInput, env: ToolEnvironment, radius: Double) -> [WorldLine] {
        var out: [WorldLine] = []
        func near(_ a: Vec3, _ b: Vec3) -> Bool {
            guard let pa = env.project(a), let pb = env.project(b) else { return false }
            let d = pb - pa, l2 = d.dot(d)
            let t = l2 < 1e-9 ? 0 : min(1, max(0, (input.screen - pa).dot(d) / l2))
            return input.screen.distance(to: pa + d * t) <= radius
        }
        let model = env.model
        for e in [model.root] + model.allEntities where !e.geometry.isEmpty && model.isVisible(e.id) {
            let world = model.worldTransform(of: e.id)
            for id in e.geometry.edges.keys {
                let seg = e.geometry.segment(id)
                let a = world.apply(toPoint: seg.a), b = world.apply(toPoint: seg.b)
                if near(a, b) { out.append(WorldLine(a: a, b: b, isGuide: false)) }
                if out.count > 40 { return out }
            }
        }
        for g in model.settings.guides {
            let a = g.point - g.direction * 1e5, b = g.point + g.direction * 1e5
            if near(a, b) { out.append(WorldLine(a: a, b: b, isGuide: true)) }
        }
        return out
    }

    /// Where two segments (guides: lines) cross, within 0.5 mm, or nil.
    static func intersection(_ p: WorldLine, _ q: WorldLine) -> Vec3? {
        let d1 = p.b - p.a, d2 = q.b - q.a, r = p.a - q.a
        let a = d1.dot(d1), e = d2.dot(d2), f = d2.dot(r)
        let b = d1.dot(d2), c = d1.dot(r)
        let den = a * e - b * b
        guard den > 1e-9 * a * e else { return nil }
        let s = (b * f - c * e) / den, t = (a * f - b * c) / den
        guard p.isGuide || (s >= -1e-6 && s <= 1 + 1e-6), q.isGuide || (t >= -1e-6 && t <= 1 + 1e-6) else { return nil }
        let x = p.a + d1 * s, y = q.a + d2 * t
        return x.distance(to: y) < 0.5 ? (x + y) * 0.5 : nil
    }

    /// Projects point snaps onto the constraint plane when one is active.
    private static func finish(_ snap: Snap, _ plane: Plane?) -> Snap {
        guard let plane else { return snap }
        var s = snap
        s.point = plane.project(snap.point)
        return s
    }
}
