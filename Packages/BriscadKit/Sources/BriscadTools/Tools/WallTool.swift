import BriscadCore
import BriscadGeometry
import BriscadModel
import BriscadParametric
import BriscadRender

/// Draws a wall run along a centreline: click points, type lengths, close on the first
/// point, Enter or Esc to finish.
@MainActor
public final class WallTool: Tool {
    public let id = ToolID.wall
    private var points: [Vec3] = []
    private var lastSnap: Snap?
    private var lockedAxis: Axis?

    public init() {}

    public func activate(_ env: ToolEnvironment) { env.status = "Klikk startpunktet for veggen." }
    public func deactivate(_ env: ToolEnvironment) { points = [] }

    public func handle(_ event: ToolEvent, _ env: ToolEnvironment) {
        switch event {
        case .move(let input), .drag(let input):
            let snap = snapped(input, env)
            lastSnap = snap
            if case .axis(let a) = snap.kind { lockedAxis = a }
            draw(env, snap)
        case .up(let input):
            let snap = lastSnap ?? snapped(input, env)
            var p = snap.point
            if points.isEmpty, snap.kind == .ground || snap.kind == .free { p.z = env.activeLevel.elevation }
            add(env, flatten(p))
        case .doubleClick:
            finish(env, closed: false)
        case .typed(let text):
            guard let a = points.last, let s = lastSnap, let length = LengthFormatter.parse(text) else { return }
            let d = flatten(s.point) - a
            guard !d.isZeroLength else { return }
            add(env, a + d.normalized * length)
        case .key(.enter, _):
            finish(env, closed: false)
        case .key(.escape, _):
            if points.count >= 2 { finish(env, closed: false) } else { points = []; env.clearOverlay() }
        case .key(let key, _):
            switch key {
            case .arrowRight: lockedAxis = .x
            case .arrowLeft: lockedAxis = .y
            default: break
            }
        default:
            break
        }
    }

    /// Inference plus snapping to the run's own start point (not geometry yet).
    private func snapped(_ input: ToolInput, _ env: ToolEnvironment) -> Snap {
        if points.count >= 2, let first = points.first, let s = env.project(first),
           s.distance(to: input.screen) <= env.pixelTolerance {
            return Snap(point: first, kind: .endpoint, hit: nil, anchor: nil)
        }
        return Inference.snap(input, in: env, anchor: points.last,
                              lockedAxis: input.modifiers.contains(.shift) ? lockedAxis : nil)
    }

    /// Walls are drawn on the active level's floor plane.
    private func flatten(_ p: Vec3) -> Vec3 {
        Vec3(p.x, p.y, points.first?.z ?? p.z)
    }

    private func add(_ env: ToolEnvironment, _ p: Vec3) {
        if let first = points.first, points.count >= 3, first.isApproximately(p) {
            finish(env, closed: true)
            return
        }
        if let last = points.last, last.isApproximately(p) { return }
        points.append(p)
        env.status = "Klikk neste punkt, skriv inn en lengde, klikk startpunktet for å lukke, Enter avslutter."
    }

    private func spec(_ env: ToolEnvironment, closed: Bool, extra: Vec3? = nil) -> WallSpec {
        var pts = points
        if let extra { pts.append(extra) }
        let local = pts.map { env.toLocal($0) }
        return WallSpec(points: local.map(\.xy), closed: closed, thickness: env.defaults.wallThickness,
                        height: env.defaults.wallHeight, baseZ: local.first?.z ?? 0, justification: env.defaults.wallJustification,
                        isExterior: env.defaults.wallType == .exterior)
    }

    private func finish(_ env: ToolEnvironment, closed: Bool) {
        defer {
            points = []
            lockedAxis = nil
            env.clearOverlay()
            env.status = "Klikk startpunktet for veggen."
        }
        guard points.count >= 2 else { return }
        let s = spec(env, closed: closed)
        let count = env.model.allEntities.filter { $0.content.wall != nil }.count
        let entity = Entity(name: "\(s.isExterior ? "Yttervegg" : "Innervegg") \(count + 1)", content: .parametric(.wall(s)))
        let ctx = env.context
        env.document.perform("Wall") { tx in tx.insert(entity, parent: ctx) }
        env.selection = [.entity(entity.id)]
    }

    private func draw(_ env: ToolEnvironment, _ snap: Snap) {
        let preview = points.isEmpty ? nil : spec(env, closed: false, extra: flatten(snap.point))
        env.setOverlay { o in
            env.drawSnap(snap, into: &o)
            guard let preview, preview.isValid else { return }
            let world = env.contextTransform
            let out = WallGenerator.generate(preview)
            let col = SIMD4<Float>(0.1, 0.1, 0.1, 1)
            let faint = SIMD4<Float>(0.3, 0.3, 0.3, 0.6)
            let z = preview.baseZ
            func w(_ p: Vec2) -> Vec3 { world.apply(toPoint: Vec3(p.x, p.y, z)) }
            for i in 0..<(preview.points.count - 1) {
                o.lines.append(RenderOverlay.Line(w(preview.points[i]), w(preview.points[i + 1]), color: faint, width: 1))
            }
            for i in 0..<(out.left.count - 1) {
                o.lines.append(RenderOverlay.Line(w(out.left[i]), w(out.left[i + 1]), color: col, width: 2))
                o.lines.append(RenderOverlay.Line(w(out.right[i]), w(out.right[i + 1]), color: col, width: 2))
            }
            if let lf = out.left.first, let rf = out.right.first { o.lines.append(RenderOverlay.Line(w(lf), w(rf), color: col, width: 2)) }
            if let ll = out.left.last, let rl = out.right.last { o.lines.append(RenderOverlay.Line(w(ll), w(rl), color: col, width: 2)) }
            for p in points { o.points.append(RenderOverlay.Point(p, color: SIMD4(0.1, 0.1, 0.1, 1), size: 6)) }
        }
        if let a = points.last {
            env.valueHint = "Lengde " + LengthFormatter.string(a.distance(to: flatten(snap.point)))
        } else {
            env.valueHint = snap.label
        }
    }
}
