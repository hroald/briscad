import BriscadCore
import BriscadGeometry
import BriscadModel
import BriscadRender
import Foundation

/// Rotates the selected entities about a vertical axis through a picked centre:
/// click the centre, click a reference direction, then click (or type degrees).
@MainActor
public final class RotateTool: Tool {
    public let id = ToolID.rotate
    private var centre: Vec3?
    private var reference: Vec3?
    private var items: Set<SelectionItem> = []
    private var lastSnap: Snap?

    public init() {}

    public func activate(_ env: ToolEnvironment) { env.status = "Select objects, click the rotation centre, a reference point, then the target angle." }
    public func deactivate(_ env: ToolEnvironment) { centre = nil; reference = nil }

    public func handle(_ event: ToolEvent, _ env: ToolEnvironment) {
        switch event {
        case .move(let input), .drag(let input):
            let snap = Inference.snap(input, in: env, anchor: centre)
            lastSnap = snap
            if let c = centre, let r = reference {
                let angle = angleBetween(c, r, snap.point)
                preview(env, angle: angle, snap: snap)
                env.valueHint = String(format: "%.1f°", angle * 180 / .pi)
            } else if let c = centre {
                env.setOverlay { o in
                    env.drawSnap(snap, into: &o)
                    o.lines.append(RenderOverlay.Line(c, snap.point, color: SIMD4(0.1, 0.1, 0.1, 1), width: 2))
                    o.points.append(RenderOverlay.Point(c, color: SIMD4(0.9, 0.2, 0.2, 1), size: 8))
                }
                env.valueHint = snap.label
            } else {
                env.setOverlay { env.drawSnap(snap, into: &$0) }
                let hit = Picker.pick(input, in: env)
                env.hover = SelectTool.item(for: hit)
            }
        case .up(let input):
            let snap = lastSnap ?? Inference.snap(input, in: env, anchor: centre)
            if centre == nil {
                if env.selection.entities.isEmpty, let hit = Picker.pick(input, in: env), let item = SelectTool.item(for: hit) {
                    env.selection = [item]
                }
                items = env.selection
                guard !items.entities.isEmpty else { env.status = "Select something to rotate first."; return }
                centre = snap.point
                env.status = "Click a reference point."
            } else if reference == nil {
                reference = snap.point
                env.status = "Click the target angle, or type degrees."
            } else if let c = centre, let r = reference {
                commit(env, angle: angleBetween(c, r, snap.point))
            }
        case .typed(let text):
            guard centre != nil, let deg = Double(text.replacingOccurrences(of: ",", with: ".").replacingOccurrences(of: "°", with: "")) else { return }
            if reference == nil, let c = centre { reference = c + .unitX }
            commit(env, angle: deg * .pi / 180)
        case .key(.escape, _):
            centre = nil
            reference = nil
            env.clearOverlay()
        default:
            break
        }
    }

    private func angleBetween(_ c: Vec3, _ r: Vec3, _ p: Vec3) -> Double {
        let a = atan2(r.y - c.y, r.x - c.x), b = atan2(p.y - c.y, p.x - c.x)
        return b - a
    }

    private func preview(_ env: ToolEnvironment, angle: Double, snap: Snap) {
        guard let c = centre, let r = reference else { return }
        env.setOverlay { o in
            env.drawSnap(snap, into: &o)
            o.lines.append(RenderOverlay.Line(c, r, color: SIMD4(0.4, 0.4, 0.4, 1), width: 1))
            o.lines.append(RenderOverlay.Line(c, snap.point, color: SIMD4(0.1, 0.1, 0.1, 1), width: 2))
            o.points.append(RenderOverlay.Point(c, color: SIMD4(0.9, 0.2, 0.2, 1), size: 8))
            let rot = Transform.rotation(angle: angle, axis: .unitZ, about: c)
            for item in items {
                guard case .entity(let id) = item, let e = env.model[id], let mesh = e.localMesh() else { continue }
                let world = env.model.worldTransform(of: id)
                let moved = mesh.transformed(by: world.inverse * rot * world)
                o.previews[id] = RenderOverlay.Preview(mesh: moved, edges: moved.featureEdges.map { (moved.positions[Int($0.0)], moved.positions[Int($0.1)]) })
            }
        }
    }

    private func commit(_ env: ToolEnvironment, angle: Double) {
        guard let c = centre else { return }
        let model = env.model
        let rot = Transform.rotation(angle: angle, axis: .unitZ, about: c)
        env.document.perform("Rotate") { tx in
            for item in items {
                guard case .entity(let id) = item, let e = model[id] else { continue }
                let parentWorld = e.parent.map { model.worldTransform(of: $0) } ?? .identity
                // new local = parent⁻¹ · rot · parent · local
                tx.setTransform(id, parentWorld.inverse * rot * parentWorld * e.transform)
            }
        }
        centre = nil
        reference = nil
        env.clearOverlay()
        env.status = "Rotated \(String(format: "%.1f", angle * 180 / .pi))°. Click a centre to rotate again."
    }
}
