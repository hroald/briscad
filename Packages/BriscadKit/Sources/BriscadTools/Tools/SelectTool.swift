import BriscadCore
import BriscadGeometry
import BriscadModel
import BriscadRender

@MainActor
public final class SelectTool: Tool {
    public let id = ToolID.select
    private var dragStart: Vec2?
    private var dragModifiers: Modifiers = []
    /// Gizmo drag in progress: handle, start value (axis parameter or angle), current value.
    private var gizmoDrag: (handle: Gizmo.Handle, centre: Vec3, start: Double, current: Double)?
    public init() {}

    public func activate(_ env: ToolEnvironment) {
        env.status = "Klikk for å velge, dra for å rotere visningen, shift-dra for å velge med boks. Dobbeltklikk en gruppe for å redigere den."
    }

    public func deactivate(_ env: ToolEnvironment) {
        env.hover = nil
    }

    public func handle(_ event: ToolEvent, _ env: ToolEnvironment) {
        switch event {
        case .move(let input):
            let hit = Picker.pick(input, in: env)
            env.hover = SelectTool.item(for: hit)
            SelectTool.drawSelection(env)
        case .drag(let input) where gizmoDrag != nil:
            guard var g = gizmoDrag else { return }
            switch g.handle {
            case .axis(let k): g.current = Gizmo.param(on: Gizmo.axes[k], through: g.centre, ray: input.ray)
            case .ring: if let a = Gizmo.angle(around: g.centre, ray: input.ray) { g.current = a }
            }
            gizmoDrag = g
            drawGizmoDrag(env, g)
        case .up where gizmoDrag != nil:
            if let g = gizmoDrag {
                switch g.handle {
                case .axis(let k):
                    let d = g.current - g.start
                    if abs(d) > 0.5 { Gizmo.apply(.translation(Gizmo.axes[k] * d), name: "Flytt", env) }
                case .ring:
                    let a = g.current - g.start
                    if abs(a) > 1e-4 { Gizmo.apply(.rotation(angle: a, axis: .unitZ, about: g.centre), name: "Roter", env) }
                }
            }
            gizmoDrag = nil
            env.toolCapturesDrag = false
            dragStart = nil
            SelectTool.drawSelection(env)
        case .drag(let input):
            if dragStart == nil { dragStart = input.screen; dragModifiers = input.modifiers }
            if dragStart!.distance(to: input.screen) > 4 { boxSelectPreview(env, from: dragStart!, to: input.screen) }
        case .up(let input):
            if let s = dragStart {
                dragStart = nil
                if s.distance(to: input.screen) > 4 {
                    boxSelect(env, from: s, to: input.screen, extend: dragModifiers.contains(.shift))
                    env.clearOverlay()
                    SelectTool.drawSelection(env)
                }
            }
        case .down(let input) where Gizmo.handle(at: input.screen, env) != nil:
            guard let h = Gizmo.handle(at: input.screen, env), let (c, _) = Gizmo.frame(env) else { return }
            let start: Double
            switch h {
            case .axis(let k): start = Gizmo.param(on: Gizmo.axes[k], through: c, ray: input.ray)
            case .ring: start = Gizmo.angle(around: c, ray: input.ray) ?? 0
            }
            gizmoDrag = (h, c, start, start)
            env.toolCapturesDrag = true
        case .down(let input):
            dragStart = input.screen
            dragModifiers = input.modifiers
            let hit = Picker.pick(input, in: env)
            let item = SelectTool.item(for: hit)
            if input.modifiers.contains(.shift) || input.modifiers.contains(.command) {
                if let item {
                    if env.selection.contains(item) { env.selection.remove(item) } else { env.selection.insert(item) }
                }
            } else {
                env.selection = item.map { [$0] } ?? []
            }
            // The piece under the cursor (a slat in a slat wall), for its own dimensions.
            if let hit, hit.kind == .entity {
                let ray = env.clipZ.map { Picker.ray(input.ray, below: $0) } ?? input.ray
                env.selectedPart = Picker.hitPart(hit.entity, model: env.model, ray: ray).map { (hit.entity, $0) }
            } else {
                env.selectedPart = nil
            }
            SelectTool.drawSelection(env)
        case .doubleClick(let input):
            let hit = Picker.pick(input, in: env)
            if let hit, hit.kind == .entity, env.model[hit.entity]?.content.isGroup == true {
                env.enterContext(hit.entity)
            } else if hit == nil {
                env.enterContext(nil)
            }
        case .key(.delete, _):
            SelectTool.deleteSelection(env)
        case .key(.escape, _):
            env.selection.removeAll()
            env.selectedPart = nil
            SelectTool.drawSelection(env)
        default:
            break
        }
    }

    /// Entities whose projected bounds fall inside the screen rectangle (window select),
    /// or that intersect it when dragged right-to-left (crossing select).
    private func boxSelect(_ env: ToolEnvironment, from a: Vec2, to b: Vec2, extend: Bool) {
        let lo = Vec2(min(a.x, b.x), min(a.y, b.y)), hi = Vec2(max(a.x, b.x), max(a.y, b.y))
        let crossing = b.x < a.x
        var picked: Set<SelectionItem> = []
        for child in env.model.children(of: env.context) where child.content.image == nil {
            let bounds = env.model.worldBounds(of: child.id)
            guard !bounds.isEmpty else { continue }
            var corners: [Vec2] = []
            for x in [bounds.min.x, bounds.max.x] { for y in [bounds.min.y, bounds.max.y] { for z in [bounds.min.z, bounds.max.z] {
                if let p = env.project(Vec3(x, y, z)) { corners.append(p) }
            } } }
            guard corners.count == 8 else { continue }
            let inside = corners.allSatisfy { $0.x >= lo.x && $0.x <= hi.x && $0.y >= lo.y && $0.y <= hi.y }
            let cmin = Vec2(corners.map(\.x).min()!, corners.map(\.y).min()!), cmax = Vec2(corners.map(\.x).max()!, corners.map(\.y).max()!)
            let overlaps = cmin.x <= hi.x && cmax.x >= lo.x && cmin.y <= hi.y && cmax.y >= lo.y
            if inside || (crossing && overlaps) { picked.insert(.entity(child.id)) }
        }
        if extend { env.selection.formUnion(picked) } else { env.selection = picked }
    }

    private func drawGizmoDrag(_ env: ToolEnvironment, _ g: (handle: Gizmo.Handle, centre: Vec3, start: Double, current: Double)) {
        env.setOverlay { o in
            Gizmo.draw(env, into: &o, active: g.handle)
            switch g.handle {
            case .axis(let k):
                let a = Gizmo.axes[k]
                o.lines.append(RenderOverlay.Line(g.centre + a * g.start, g.centre + a * g.current, color: SIMD4(0.1, 0.1, 0.1, 1), width: 2))
                o.points.append(RenderOverlay.Point(g.centre + a * (g.current - g.start), color: SIMD4(0.1, 0.1, 0.1, 1)))
            case .ring:
                break
            }
        }
        switch g.handle {
        case .axis: env.valueHint = "Flytt " + LengthFormatter.string(g.current - g.start)
        case .ring: env.valueHint = String(format: "Roter %.1f°", (g.current - g.start) * 180 / .pi)
        }
    }

    private func boxSelectPreview(_ env: ToolEnvironment, from a: Vec2, to b: Vec2) {
        env.status = b.x < a.x ? "Kryssvalg: alt som berører boksen." : "Vindusvalg: objekter helt innenfor boksen."
        env.valueHint = "\(Int(abs(b.x - a.x))) × \(Int(abs(b.y - a.y))) px"
        env.setOverlay { o in o.screenRect = (a, b) }
    }

    static func item(for hit: PickHit?) -> SelectionItem? {
        guard let hit else { return nil }
        switch hit.kind {
        case .vertex: return hit.vertex == nil ? .entity(hit.entity) : nil
        case .edge: return hit.edge.map { .edge(hit.entity, $0) }
        case .face: return hit.face.map { .face(hit.entity, $0) }
        case .entity: return .entity(hit.entity)
        }
    }

    public static func drawSelection(_ env: ToolEnvironment) {
        let sel = SIMD4<Float>(0.0, 0.45, 1.0, 0.35)
        let selEdge = SIMD4<Float>(0.0, 0.45, 1.0, 1)
        let hov = SIMD4<Float>(0.0, 0.65, 1.0, 0.2)
        let hovEdge = SIMD4<Float>(0.0, 0.65, 1.0, 1)
        env.setOverlay { o in
            for item in env.selection {
                switch item {
                case .face(let e, let f): o.faceHighlights.append(.init(entity: e, face: f, color: sel))
                case .edge(let e, let ed): o.edgeHighlights.append(.init(entity: e, edge: ed, color: selEdge, width: 3))
                case .entity: break
                }
            }
            // The selected piece outlined in orange, drawn over everything.
            if let sp = env.selectedPart, env.selection.contains(.entity(sp.entity)), let mesh = env.model[sp.entity]?.localMesh(),
               mesh.parts.indices.contains(sp.index) {
                let world = env.model.worldTransform(of: sp.entity)
                let part = mesh.partMesh(sp.index)
                for (i, j) in part.featureEdges {
                    o.lines.append(.init(world.apply(toPoint: part.positions[Int(i)]), world.apply(toPoint: part.positions[Int(j)]),
                                         color: SIMD4(1.0, 0.45, 0.0, 1), width: 3))
                }
            }
            Gizmo.draw(env, into: &o)
            if let h = env.hover, !env.selection.contains(h) {
                switch h {
                case .face(let e, let f): o.faceHighlights.append(.init(entity: e, face: f, color: hov))
                case .edge(let e, let ed): o.edgeHighlights.append(.init(entity: e, edge: ed, color: hovEdge, width: 2))
                case .entity: break
                }
            }
        }
    }

    public static func deleteSelection(_ env: ToolEnvironment) {
        guard !env.selection.isEmpty else { return }
        let items = env.selection
        env.document.perform("Delete") { tx in
            for item in items {
                if case .entity(let e) = item { tx.remove(e) }
            }
            var byEntity: [EntityID: [SelectionItem]] = [:]
            for item in items where !(item.isEntity) { byEntity[item.entity, default: []].append(item) }
            for (e, parts) in byEntity {
                tx.modifyGeometry(e) { g in
                    for p in parts {
                        if case .face(_, let f) = p { g.eraseFace(f) }
                    }
                    for p in parts {
                        if case .edge(_, let ed) = p { g.eraseEdge(ed) }
                    }
                }
            }
        }
        env.selection.removeAll()
        env.hover = nil
        env.clearOverlay()
    }
}

extension SelectionItem {
    var isEntity: Bool { if case .entity = self { true } else { false } }
}
