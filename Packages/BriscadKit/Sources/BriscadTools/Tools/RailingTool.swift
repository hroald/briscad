import BriscadCore
import BriscadGeometry
import BriscadModel
import BriscadParametric
import BriscadRender

/// Draws a railing along clicked points on the active floor; Enter, Esc or a double click
/// finishes. Height and infill come from the option bar.
@MainActor
public final class RailingTool: Tool {
    public let id = ToolID.railing
    private var points: [Vec3] = []
    private var lastSnap: Snap?

    public init() {}

    public func activate(_ env: ToolEnvironment) { env.status = "Klikk der rekkverket starter." }
    public func deactivate(_ env: ToolEnvironment) { points = [] }

    public func handle(_ event: ToolEvent, _ env: ToolEnvironment) {
        switch event {
        case .move(let input), .drag(let input):
            let snap = Inference.snap(input, in: env, anchor: points.last)
            lastSnap = snap
            draw(env, snap)
        case .up(let input):
            var p = (lastSnap ?? Inference.snap(input, in: env, anchor: points.last)).point
            if let first = points.first { p.z = first.z }
            if let last = points.last, last.isApproximately(p) { return }
            points.append(p)
            env.status = "Klikk neste punkt eller skriv inn en lengde; Enter avslutter."
        case .typed(let text):
            guard let a = points.last, let s = lastSnap, let length = LengthFormatter.parse(text) else { return }
            var d = s.point - a
            d.z = 0
            guard !d.isZeroLength else { return }
            points.append(a + d.normalized * length)
        case .doubleClick, .key(.enter, _), .key(.escape, _):
            finish(env)
        default:
            break
        }
    }

    private func spec(_ env: ToolEnvironment, extra: Vec3? = nil) -> RailingSpec {
        var pts = points
        if let extra, let z = points.first?.z { pts.append(Vec3(extra.x, extra.y, z)) }
        let local = pts.map { env.toLocal($0) }
        let d = env.defaults
        return RailingSpec(path: local.map(\.xy), baseZ: local.first?.z ?? 0, height: d.railingHeight, infill: d.railingInfill,
                           location: d.railingLocation, fallHeight: max(0, (pts.first?.z ?? 0) - (env.model.settings.sortedLevels.first?.elevation ?? 0)))
    }

    private func finish(_ env: ToolEnvironment) {
        defer { points = []; env.clearOverlay(); env.status = "Klikk der rekkverket starter." }
        guard points.count >= 2 else { return }
        let s = spec(env)
        let n = env.model.allEntities.filter { $0.content.railing != nil }.count + 1
        let entity = Entity(name: "Rekkverk \(n)", content: .parametric(.railing(s)))
        let ctx = env.context
        env.document.perform("Railing") { tx in tx.insert(entity, parent: ctx) }
        env.selection = [.entity(entity.id)]
    }

    private func draw(_ env: ToolEnvironment, _ snap: Snap) {
        let preview = points.isEmpty ? nil : spec(env, extra: snap.point)
        env.setOverlay { o in
            env.drawSnap(snap, into: &o)
            guard let preview else { return }
            let world = env.contextTransform
            let top = preview.baseZ + preview.height
            for i in 0..<(preview.path.count - 1) {
                let a = preview.path[i], b = preview.path[i + 1]
                for z in [preview.baseZ, top] {
                    o.lines.append(RenderOverlay.Line(world.apply(toPoint: Vec3(a.x, a.y, z)), world.apply(toPoint: Vec3(b.x, b.y, z)), color: SIMD4(0.1, 0.1, 0.1, 1), width: 2))
                }
                o.lines.append(RenderOverlay.Line(world.apply(toPoint: Vec3(b.x, b.y, preview.baseZ)), world.apply(toPoint: Vec3(b.x, b.y, top)), color: SIMD4(0.1, 0.1, 0.1, 1), width: 2))
            }
        }
        env.valueHint = points.last.map { "Lengde " + LengthFormatter.string(Vec2($0.x, $0.y).distance(to: Vec2(snap.point.x, snap.point.y))) } ?? snap.label
    }
}
