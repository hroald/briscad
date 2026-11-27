import BriscadCore
import BriscadGeometry
import BriscadModel
import BriscadRender

/// Applies the current colour to the entity under the cursor.
@MainActor
public final class PaintTool: Tool {
    public let id = ToolID.paint
    public init() {}

    public func activate(_ env: ToolEnvironment) { env.status = "Klikk en flate for å gi den valgt materiale (eller farge). Alt-klikk henter materialet fra flaten." }
    public func deactivate(_ env: ToolEnvironment) {}

    public func handle(_ event: ToolEvent, _ env: ToolEnvironment) {
        switch event {
        case .move(let input):
            let hit = Picker.pick(input, in: env)
            env.hover = SelectTool.item(for: hit)
            SelectTool.drawSelection(env)
        case .up(let input):
            guard let hit = Picker.pick(input, in: env), hit.kind == .entity || (hit.kind == .vertex && hit.vertex == nil) else { return }
            let slot = Picker.hitSlot(hit.entity, model: env.model, ray: input.ray)
            if input.modifiers.contains(.option) {
                if let e = env.model[hit.entity] {
                    env.defaults.paintMaterial = e.materialID(slot: slot)
                    if let c = e.displayColor { env.defaults.paintColor = c }
                }
                return
            }
            if let material = env.defaults.paintMaterial {
                env.document.perform("Paint") { tx in tx.setMaterial(hit.entity, slot: slot, material) }
            } else {
                let color = env.defaults.paintColor
                env.document.perform("Paint") { tx in tx.setColor(hit.entity, color) }
            }
        default:
            break
        }
    }
}
