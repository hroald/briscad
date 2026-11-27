import BriscadCore
import BriscadGeometry
import BriscadModel
import BriscadParametric
import BriscadRender
import Foundation

/// Places a stair: click the bottom of the first flight, then click (or type a length)
/// in the direction it climbs. The stair climbs to the next level.
@MainActor
public final class StairTool: Tool {
    public let id = ToolID.stair
    private var start: Vec3?
    private var lastSnap: Snap?

    public init() {}

    public func activate(_ env: ToolEnvironment) { env.status = "Click where the stair starts (bottom, right-hand edge seen climbing)." }
    public func deactivate(_ env: ToolEnvironment) { start = nil }

    public func handle(_ event: ToolEvent, _ env: ToolEnvironment) {
        switch event {
        case .move(let input), .drag(let input):
            let snap = Inference.snap(input, in: env, anchor: start)
            lastSnap = snap
            draw(env, snap)
        case .up(let input):
            let snap = lastSnap ?? Inference.snap(input, in: env, anchor: start)
            var p = snap.point
            if start == nil {
                if snap.kind == .ground || snap.kind == .free { p.z = env.activeLevel.elevation }
                start = p
                env.status = "Click in the climbing direction (the length is solved from the rise)."
            } else if let s = start {
                p.z = s.z
                commit(env, from: s, towards: p)
            }
        case .typed(let text):
            guard let s = start, let snap = lastSnap, let _ = LengthFormatter.parse(text) else { return }
            commit(env, from: s, towards: Vec3(snap.point.x, snap.point.y, s.z))
        case .key(.escape, _):
            start = nil
            env.clearOverlay()
        default:
            break
        }
    }

    private func spec(_ env: ToolEnvironment, from s: Vec3, towards p: Vec3) -> StairSpec? {
        let d = (p - s)
        guard d.xy.length > 10 else { return nil }
        let local = env.toLocal(s)
        let dirWorld = Vec2(d.x, d.y).normalized
        let localDir = env.toLocal(vector: Vec3(dirWorld.x, dirWorld.y, 0))
        return StairSpec(kind: env.defaults.stairKind, origin: local.xy, direction: atan2(localDir.y, localDir.x),
                         turnsLeft: env.defaults.stairTurnsLeft, baseZ: local.z, totalRise: env.activeLevelRise,
                         width: env.defaults.stairWidth)
    }

    private func commit(_ env: ToolEnvironment, from s: Vec3, towards p: Vec3) {
        guard let spec = spec(env, from: s, towards: p) else { return }
        let count = env.model.allEntities.filter { $0.content.stair != nil }.count
        let entity = Entity(name: "Trapp \(count + 1)", content: .parametric(.stair(spec)))
        let ctx = env.context
        env.document.perform("Stair") { tx in tx.insert(entity, parent: ctx) }
        env.selection = [.entity(entity.id)]
        start = nil
        env.clearOverlay()
        env.status = "Click where the stair starts (bottom, right-hand edge seen climbing)."
    }

    private func draw(_ env: ToolEnvironment, _ snap: Snap) {
        env.setOverlay { o in
            env.drawSnap(snap, into: &o)
            guard let s = start, let spec = spec(env, from: s, towards: Vec3(snap.point.x, snap.point.y, s.z)) else { return }
            let out = StairGenerator.generate(spec)
            let world = env.contextTransform
            let col = SIMD4<Float>(0.1, 0.1, 0.1, 1)
            for poly in out.footprint {
                let ring = poly.outer
                for i in ring.indices {
                    let a = world.apply(toPoint: Vec3(ring[i].x, ring[i].y, spec.baseZ))
                    let b = world.apply(toPoint: Vec3(ring[(i + 1) % ring.count].x, ring[(i + 1) % ring.count].y, spec.baseZ))
                    o.lines.append(RenderOverlay.Line(a, b, color: col, width: 2))
                }
            }
            // Step edges.
            let sol = out.solution
            for p in out.snapPoints { o.points.append(RenderOverlay.Point(world.apply(toPoint: p), color: SIMD4(0.3, 0.3, 0.3, 0.7), size: 4)) }
            env.valueHint = "\(sol.risers) opptrinn × \(Int(sol.riserHeight.rounded())) mm, inntrinn \(Int(sol.going.rounded())) mm, \(Int(sol.angleDegrees.rounded()))°"
        }
        if start == nil { env.valueHint = snap.label }
    }
}
