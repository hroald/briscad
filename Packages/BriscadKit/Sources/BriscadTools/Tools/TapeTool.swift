import BriscadCore
import BriscadGeometry
import BriscadModel
import BriscadParametric
import BriscadRender

/// Measures between two snapped points and, if enabled, creates a dimension object.
@MainActor
public final class TapeTool: Tool {
    public let id = ToolID.tape
    private var start: Vec3?
    private var lastSnap: Snap?

    public init() {}

    public func activate(_ env: ToolEnvironment) { env.status = "Klikk første punkt å måle fra." }
    public func deactivate(_ env: ToolEnvironment) { start = nil }

    public func handle(_ event: ToolEvent, _ env: ToolEnvironment) {
        switch event {
        case .move(let input), .drag(let input):
            let snap = Inference.snap(input, in: env, anchor: start)
            lastSnap = snap
            env.setOverlay { o in
                env.drawSnap(snap, into: &o)
                if let s = start {
                    o.lines.append(RenderOverlay.Line(s, snap.point, color: SIMD4(0.1, 0.1, 0.1, 1), width: 2))
                    o.points.append(RenderOverlay.Point(s, color: SIMD4(0.1, 0.1, 0.1, 1), size: 6))
                }
            }
            if let s = start {
                let d = snap.point - s
                env.valueHint = "\(LengthFormatter.string(d.length))  (Δx \(Int(d.x.rounded())), Δy \(Int(d.y.rounded())), Δz \(Int(d.z.rounded())))"
            } else {
                env.valueHint = snap.label
            }
        case .up(let input):
            let snap = lastSnap ?? Inference.snap(input, in: env, anchor: start)
            if let s = start, input.modifiers.contains(.option) {
                // Alt: a guide line through the second point, parallel to the edge the first
                // click was on (or along the measured line).
                let d = env.referenceDirection ?? (snap.point - s).normalized
                env.document.perform("Hjelpelinje") { tx in tx.modifySettings { $0.guides.append(Guide(point: snap.point, direction: d)) } }
                start = nil
                env.clearOverlay()
                env.status = "Hjelpelinje lagt til \(LengthFormatter.string(s.distance(to: snap.point))) fra kanten."
            } else if let s = start {
                let length = s.distance(to: snap.point)
                env.status = "Avstand \(LengthFormatter.string(length)). Klikk første punkt for å måle igjen."
                if env.defaults.tapeCreatesDimension, length > Tolerance.length {
                    let a = env.toLocal(s), b = env.toLocal(snap.point)
                    // Offset perpendicular to the measured line, horizontal when possible.
                    let d = (b - a).normalized
                    var perp = Vec3.unitZ.cross(d)
                    if perp.isZeroLength { perp = .unitX }
                    let spec = DimensionSpec(from: a, to: b, offset: perp.normalized * env.defaults.dimensionOffset)
                    let count = env.model.allEntities.filter { $0.content.dimension != nil }.count
                    let entity = Entity(name: "Mål \(count + 1)", content: .parametric(.dimension(spec)))
                    let ctx = env.context
                    env.document.perform("Dimension") { tx in tx.insert(entity, parent: ctx) }
                }
                start = nil
                env.clearOverlay()
            } else {
                start = snap.point
                env.status = "Klikk andre punkt."
            }
        case .key(.escape, _):
            start = nil
            env.clearOverlay()
        default:
            break
        }
    }
}
