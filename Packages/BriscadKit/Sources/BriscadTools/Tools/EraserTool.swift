import BriscadCore
import BriscadGeometry
import BriscadModel
import BriscadRender

@MainActor
public final class EraserTool: Tool {
    public let id = ToolID.eraser
    public init() {}

    public func activate(_ env: ToolEnvironment) { env.status = "Klikk en kant eller et objekt for å viske det ut." }
    public func deactivate(_ env: ToolEnvironment) {}

    public func handle(_ event: ToolEvent, _ env: ToolEnvironment) {
        switch event {
        case .move(let input):
            let hit = Picker.pick(input, in: env)
            env.setOverlay { o in
                if let hit, hit.kind == .edge, let e = hit.edge {
                    o.edgeHighlights.append(.init(entity: hit.entity, edge: e, color: SIMD4(0.9, 0.2, 0.2, 1), width: 3))
                }
            }
        case .down(let input), .drag(let input):
            let hit = Picker.pick(input, in: env)
            guard let hit else { return }
            switch hit.kind {
            case .edge:
                guard let e = hit.edge else { return }
                env.document.perform("Erase") { tx in tx.modifyGeometry(hit.entity) { $0.eraseEdge(e) } }
            case .entity:
                env.document.perform("Erase") { tx in tx.remove(hit.entity) }
            default:
                break
            }
            env.clearOverlay()
        default:
            break
        }
    }
}
