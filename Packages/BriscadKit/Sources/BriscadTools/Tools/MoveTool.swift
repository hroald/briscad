import BriscadCore
import BriscadGeometry
import BriscadModel
import BriscadRender

@MainActor
public final class MoveTool: Tool {
    public let id = ToolID.move
    private struct Active {
        var items: Set<SelectionItem>
        var vertices: [EntityID: Set<SketchMesh.VertexID>]
        var anchor: Vec3
        var delta: Vec3 = .zero
        var downScreen: Vec2
        var sticky = false
    }
    private var active: Active?
    private var lastSnap: Snap?
    private var lockedAxis: Axis?

    public init() {}

    public func activate(_ env: ToolEnvironment) { env.status = "Klikk det som skal flyttes, og deretter hvor det skal." }
    public func deactivate(_ env: ToolEnvironment) { active = nil }

    public func handle(_ event: ToolEvent, _ env: ToolEnvironment) {
        switch event {
        case .move(let input), .drag(let input):
            if let a = active {
                let snap = Inference.snap(input, in: env, anchor: a.anchor, lockedAxis: input.modifiers.contains(.shift) ? lockedAxis : nil)
                lastSnap = snap
                if case .axis(let ax) = snap.kind { lockedAxis = ax }
                update(env, delta: snap.point - a.anchor, snap: snap)
            } else {
                let hit = Picker.pick(input, in: env)
                env.hover = SelectTool.item(for: hit)
                SelectTool.drawSelection(env)
            }
        case .down(let input):
            guard active == nil else { return }
            let hit = Picker.pick(input, in: env)
            let snap = Inference.snap(input, in: env)
            // Option: move a copy instead (SketchUp's Ctrl/Option modifier).
            if input.modifiers.contains(.option) {
                if let hit, let item = SelectTool.item(for: hit), !env.selection.contains(item) { env.selection = [item] }
                if !env.selection.entities.isEmpty { env.duplicateSelection() }
            }
            start(env, hit: hit, at: snap.point, screen: input.screen)
        case .up(let input):
            guard var a = active else { return }
            if a.sticky || input.screen.distance(to: a.downScreen) > 3 {
                if let s = lastSnap { a.delta = s.point - a.anchor; active = a }
                commit(env)
            } else {
                a.sticky = true
                active = a
            }
        case .typed(let text):
            guard var a = active, let d = LengthFormatter.parse(text), !a.delta.isZeroLength else { return }
            a.delta = a.delta.normalized * d
            active = a
            commit(env)
        case .key(.escape, _):
            active = nil
            env.clearOverlay()
        case .key(let key, _):
            switch key {
            case .arrowRight: lockedAxis = .x
            case .arrowLeft: lockedAxis = .y
            case .arrowUp: lockedAxis = .z
            default: break
            }
        default:
            break
        }
    }

    private func start(_ env: ToolEnvironment, hit: PickHit?, at point: Vec3, screen: Vec2) {
        var items = env.selection
        var vertices: [EntityID: Set<SketchMesh.VertexID>] = [:]
        if let hit {
            let picked = SelectTool.item(for: hit)
            if let picked, !items.contains(picked) { items = [picked] }
            if hit.kind == .vertex, let v = hit.vertex {
                items = []
                vertices[hit.entity] = [v]
            }
        }
        guard !items.isEmpty || !vertices.isEmpty else { return }
        for item in items {
            guard let g = env.model[item.entity]?.geometry else { continue }
            switch item {
            case .face(_, let f):
                if let face = g.faces[f] { vertices[item.entity, default: []].formUnion(face.loops.flatMap { $0 }) }
            case .edge(_, let e):
                if let ed = g.edges[e] { vertices[item.entity, default: []].formUnion([ed.a, ed.b]) }
            case .entity: break
            }
        }
        active = Active(items: items, vertices: vertices, anchor: point, downScreen: screen)
        env.selection = items
        env.status = "Flytt til målet og klikk, eller skriv inn en avstand."
    }

    private func update(_ env: ToolEnvironment, delta: Vec3, snap: Snap) {
        guard var a = active else { return }
        a.delta = delta
        active = a
        env.setOverlay { o in
            env.drawSnap(snap, into: &o)
            o.lines.append(RenderOverlay.Line(a.anchor, a.anchor + delta, color: SIMD4(0.1, 0.1, 0.1, 1), width: 2))
            // Entity previews: transformed local mesh.
            for item in a.items {
                if case .entity(let id) = item, let e = env.model[id], let mesh = e.localMesh() {
                    let world = env.model.worldTransform(of: id)
                    let localDelta = world.inverse.apply(toVector: delta)
                    let moved = mesh.transformed(by: .translation(localDelta))
                    let edges = moved.featureEdges.map { (moved.positions[Int($0.0)], moved.positions[Int($0.1)]) }
                    o.previews[id] = RenderOverlay.Preview(mesh: moved, edges: edges)
                }
            }
            for (id, verts) in a.vertices {
                guard var g = env.model[id]?.geometry else { continue }
                let world = env.model.worldTransform(of: id)
                g.moveVertices(verts, by: world.inverse.apply(toVector: delta))
                let r = g.renderable()
                o.previews[id] = RenderOverlay.Preview(mesh: r.mesh, edges: r.edgeSegments.map { ($0.1, $0.2) })
            }
        }
        env.valueHint = "Avstand " + LengthFormatter.string(delta.length)
    }

    private func commit(_ env: ToolEnvironment) {
        guard let a = active else { return }
        active = nil
        lockedAxis = nil
        env.clearOverlay()
        guard !a.delta.isZeroLength else { return }
        let model = env.model
        env.document.perform("Move") { tx in
            for item in a.items {
                if case .entity(let id) = item, let e = model[id] {
                    let parentWorld = e.parent.map { model.worldTransform(of: $0) } ?? .identity
                    let localDelta = parentWorld.inverse.apply(toVector: a.delta)
                    tx.setTransform(id, Transform.translation(localDelta) * e.transform)
                }
            }
            for (id, verts) in a.vertices {
                let world = model.worldTransform(of: id)
                tx.modifyGeometry(id) { $0.moveVertices(verts, by: world.inverse.apply(toVector: a.delta)) }
            }
        }
        env.status = "Klikk det som skal flyttes, og deretter hvor det skal."
    }
}
