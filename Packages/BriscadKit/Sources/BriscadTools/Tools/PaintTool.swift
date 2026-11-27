import BriscadCore
import BriscadGeometry
import BriscadModel
import BriscadRender

/// Applies the current colour to the entity under the cursor.
@MainActor
public final class PaintTool: Tool {
    public let id = ToolID.paint
    public init() {}

    public func activate(_ env: ToolEnvironment) { env.status = "Click an object to paint it with the current colour. Option-click to pick a colour from it." }
    public func deactivate(_ env: ToolEnvironment) {}

    public func handle(_ event: ToolEvent, _ env: ToolEnvironment) {
        switch event {
        case .move(let input):
            let hit = Picker.pick(input, in: env)
            env.hover = SelectTool.item(for: hit)
            SelectTool.drawSelection(env)
        case .up(let input):
            guard let hit = Picker.pick(input, in: env), hit.kind == .entity || (hit.kind == .vertex && hit.vertex == nil) else { return }
            if input.modifiers.contains(.option) {
                if let c = env.model[hit.entity]?.displayColor { env.defaults.paintColor = c }
                return
            }
            let color = env.defaults.paintColor
            env.document.perform("Paint") { tx in tx.setColor(hit.entity, color) }
        default:
            break
        }
    }
}
