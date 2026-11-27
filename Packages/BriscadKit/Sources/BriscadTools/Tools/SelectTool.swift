import BriscadCore
import BriscadGeometry
import BriscadModel
import BriscadRender

@MainActor
public final class SelectTool: Tool {
    public let id = ToolID.select
    public init() {}

    public func activate(_ env: ToolEnvironment) {
        env.status = "Click to select. Shift-click to add. Double-click a group to edit it."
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
        case .down(let input):
            let hit = Picker.pick(input, in: env)
            let item = SelectTool.item(for: hit)
            if input.modifiers.contains(.shift) || input.modifiers.contains(.command) {
                if let item {
                    if env.selection.contains(item) { env.selection.remove(item) } else { env.selection.insert(item) }
                }
            } else {
                env.selection = item.map { [$0] } ?? []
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
            SelectTool.drawSelection(env)
        default:
            break
        }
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

    static func drawSelection(_ env: ToolEnvironment) {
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
