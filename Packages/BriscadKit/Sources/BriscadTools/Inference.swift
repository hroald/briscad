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
        case endpoint, midpoint, onEdge, onFace, onEntity, axis(Axis), onPlane, ground, free
    }
    public var point: Vec3
    public var kind: Kind
    public var hit: PickHit?
    /// For axis snaps: the anchor the axis line passes through.
    public var anchor: Vec3?

    public var label: String {
        switch kind {
        case .endpoint: "Endpoint"
        case .midpoint: "Midpoint"
        case .onEdge: "On Edge"
        case .onFace: "On Face"
        case .onEntity: "On Object"
        case .axis(.x): "On Red Axis"
        case .axis(.y): "On Green Axis"
        case .axis(.z): "On Blue Axis"
        case .onPlane: "On Plane"
        case .ground: "On Ground"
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
        plane: Plane? = nil
    ) -> Snap {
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

        // Midpoints of context edges.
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
            return finish(Snap(point: hit.point, kind: .onEdge, hit: hit, anchor: nil), plane)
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

    /// Projects point snaps onto the constraint plane when one is active.
    private static func finish(_ snap: Snap, _ plane: Plane?) -> Snap {
        guard let plane else { return snap }
        var s = snap
        s.point = plane.project(snap.point)
        return s
    }
}
