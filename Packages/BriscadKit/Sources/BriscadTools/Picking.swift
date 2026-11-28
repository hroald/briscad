import BriscadCore
import BriscadGeometry
import BriscadModel

/// Result of picking in the viewport. `point` is in world space.
public struct PickHit: Sendable, Equatable {
    public enum Kind: Sendable, Equatable { case vertex, edge, face, entity }
    public var kind: Kind
    public var entity: EntityID
    public var vertex: SketchMesh.VertexID?
    public var edge: SketchMesh.EdgeID?
    public var face: SketchMesh.FaceID?
    public var point: Vec3
    public var t: Double
}

public enum Picker {
    /// Picks loose geometry of `context` (vertices, edges, faces, by screen proximity for
    /// vertices/edges) and child entities of `context` (by ray hit).
    @MainActor
    public static func pick(_ input: ToolInput, in env: ToolEnvironment) -> PickHit? {
        let model = env.document.model
        let context = env.context
        guard let ctx = model[context] else { return nil }
        let world = model.worldTransform(of: context)
        // In the interior view nothing above the cut is visible, so nothing above it can be
        // hit: start the ray where it enters the visible half-space and drop hits above it.
        let ray = env.clipZ.map { Picker.ray(input.ray, below: $0) } ?? input.ray
        let localRay = world.inverse.apply(to: ray)
        let g = ctx.geometry
        let tol = env.pixelTolerance

        // Vertices by screen distance.
        var bestVertex: (SketchMesh.VertexID, Double, Vec3)? = nil
        for (id, p) in g.vertices {
            let wp = world.apply(toPoint: p)
            guard let s = env.project(wp) else { continue }
            let d = s.distance(to: input.screen)
            if d <= tol, bestVertex == nil || d < bestVertex!.1 { bestVertex = (id, d, wp) }
        }
        if let (v, _, wp) = bestVertex {
            return PickHit(kind: .vertex, entity: context, vertex: v, edge: nil, face: nil, point: wp, t: input.ray.closestParameter(to: wp))
        }
        // Snap points of child entities (box corners, wall corners) and the vertices of
        // child groups' line work (imported drawings), within a sane count.
        var bestSnap: (EntityID, Double, Vec3)? = nil
        var snapSources = model.children(of: context)
        for child in model.children(of: context) where child.content.sketch != nil { snapSources += model.children(of: child.id) }
        for child in snapSources {
            let cw = model.worldTransform(of: child.id)
            var candidates = child.content.snapPoints()
            if child.content.isGroup, child.geometry.vertices.count <= 20_000 {
                candidates += child.geometry.vertices.values
            }
            for p in candidates {
                let wp = cw.apply(toPoint: p)
                guard let s = env.project(wp) else { continue }
                let d = s.distance(to: input.screen)
                if d <= tol, bestSnap == nil || d < bestSnap!.1 { bestSnap = (child.id, d, wp) }
            }
        }
        if let (id, _, wp) = bestSnap {
            return PickHit(kind: .vertex, entity: id, vertex: nil, edge: nil, face: nil, point: wp, t: input.ray.closestParameter(to: wp))
        }

        // Edges by screen distance to the projected segment.
        var bestEdge: (SketchMesh.EdgeID, Double, Vec3)? = nil
        for id in g.edges.keys {
            let seg = g.segment(id)
            let a = world.apply(toPoint: seg.a), b = world.apply(toPoint: seg.b)
            guard let sa = env.project(a), let sb = env.project(b) else { continue }
            let s2 = Segment(Vec3(sa.x, sa.y, 0), Vec3(sb.x, sb.y, 0))
            let (_, u) = s2.closestPoint(to: Vec3(input.screen.x, input.screen.y, 0))
            let d = s2.point(at: u).distance(to: Vec3(input.screen.x, input.screen.y, 0))
            if d <= tol, bestEdge == nil || d < bestEdge!.1 {
                // 3D point: closest point on the world segment to the ray.
                let ws = Segment(a, b)
                let p: Vec3
                if let (s, _) = ws.closestParameters(toLine: input.ray) { p = ws.point(at: min(1, max(0, s))) } else { p = ws.point(at: u) }
                bestEdge = (id, d, p)
            }
        }
        if let (e, _, wp) = bestEdge {
            return PickHit(kind: .edge, entity: context, vertex: nil, edge: e, face: nil, point: wp, t: input.ray.closestParameter(to: wp))
        }

        // Faces of the context geometry.
        var best: PickHit? = nil
        if let hit = g.pick(localRay) {
            let wp = world.apply(toPoint: hit.point)
            if env.clipZ.map({ wp.z <= $0 + 1 }) ?? true {
                best = PickHit(kind: .face, entity: context, vertex: nil, edge: nil, face: hit.face, point: wp, t: input.ray.closestParameter(to: wp))
            }
        }
        // Child entities, picked as wholes (walls generated inside a sketch entity count as
        // children too). Hidden (clipped) ones are skipped.
        var pickable = model.children(of: context)
        for child in model.children(of: context) where child.content.sketch != nil { pickable += model.children(of: child.id) }
        for child in pickable {
            if child.content.image != nil { continue }   // underlays are never picked
            if let clip = env.clipZ, model.worldBounds(of: child.id).min.z >= clip { continue }
            if let hit = pickSubtree(child.id, model: model, ray: ray), env.clipZ.map({ hit.point.z <= $0 + 1 }) ?? true {
                let t = input.ray.closestParameter(to: hit.point)
                if best == nil || t < best!.t {
                    best = PickHit(kind: .entity, entity: child.id, vertex: nil, edge: nil, face: nil, point: hit.point, t: t)
                }
            }
        }
        return best
    }

    /// The part of `ray` at or below `clip`: a ray starting above the plane and heading
    /// down is moved to where it crosses it.
    static func ray(_ ray: Ray, below clip: Double) -> Ray {
        guard ray.origin.z > clip, ray.direction.z < -1e-12 else { return ray }
        let t = (clip - ray.origin.z) / ray.direction.z
        return Ray(origin: ray.point(at: t + 0.01), direction: ray.direction)
    }

    /// World normal of the triangle a ray hits on an entity's own mesh.
    public static func hitNormal(_ id: EntityID, model: Model, ray: Ray) -> Vec3? {
        guard let e = model[id], let mesh = e.localMesh() else { return nil }
        let world = model.worldTransform(of: id)
        let local = world.inverse.apply(to: ray)
        guard let hit = mesh.intersect(local) else { return nil }
        let i = hit.triangle * 3
        let a = mesh.positions[Int(mesh.indices[i])], b = mesh.positions[Int(mesh.indices[i + 1])], c = mesh.positions[Int(mesh.indices[i + 2])]
        let n = (b - a).cross(c - a)
        guard !n.isZeroLength else { return nil }
        return world.apply(toNormal: n.normalized).normalized
    }

    /// Material slot of the triangle a ray hits on an entity's own mesh (0 if none).
    public static func hitSlot(_ id: EntityID, model: Model, ray: Ray) -> Int {
        guard let e = model[id], let mesh = e.localMesh() else { return 0 }
        let local = model.worldTransform(of: id).inverse.apply(to: ray)
        guard let hit = mesh.intersect(local) else { return 0 }
        return Int(mesh.slot(ofTriangle: hit.triangle))
    }

    /// The physical part (index into the mesh's parts) a ray hits on an entity's own mesh.
    public static func hitPart(_ id: EntityID, model: Model, ray: Ray) -> Int? {
        guard let e = model[id], let mesh = e.localMesh(), !mesh.parts.isEmpty else { return nil }
        let local = model.worldTransform(of: id).inverse.apply(to: ray)
        guard let hit = mesh.intersect(local) else { return nil }
        return mesh.part(ofTriangle: hit.triangle)
    }

    static func pickSubtree(_ id: EntityID, model: Model, ray: Ray) -> (t: Double, point: Vec3)? {
        var best: (Double, Vec3)? = nil
        func visit(_ eid: EntityID) {
            guard let e = model[eid] else { return }
            if let mesh = e.localMesh() {
                let world = model.worldTransform(of: eid)
                if mesh.bounds.transformed(by: world).intersect(ray) != nil {
                    let local = world.inverse.apply(to: ray)
                    if let hit = mesh.intersect(local) {
                        let p = world.apply(toPoint: local.point(at: hit.t))
                        let t = ray.closestParameter(to: p)
                        if t >= 0, best == nil || t < best!.0 { best = (t, p) }
                    }
                }
            }
            for c in e.children { visit(c) }
        }
        visit(id)
        return best.map { (t: $0.0, point: $0.1) }
    }
}
