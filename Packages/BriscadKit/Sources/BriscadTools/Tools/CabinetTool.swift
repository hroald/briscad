import BriscadCore
import BriscadGeometry
import BriscadModel
import BriscadParametric
import BriscadRender
import Foundation

/// Places cabinets with their back against the wall under the cursor, snapping to the
/// ends of neighbouring cabinets along that wall. Without a wall they go on the floor
/// facing −y.
@MainActor
public final class CabinetTool: Tool {
    public let id = ToolID.cabinet
    private var candidate: (spec: CabinetSpec, transform: Transform)?
    /// The wall the candidate stands against: the cabinet will move with it.
    private var hostWall: EntityID?

    public init() {}

    public func activate(_ env: ToolEnvironment) { env.status = "Pek langs en vegg og klikk for å plassere et skap (fester seg til naboskap)." }
    public func deactivate(_ env: ToolEnvironment) { candidate = nil }

    public func handle(_ event: ToolEvent, _ env: ToolEnvironment) {
        switch event {
        case .move(let input), .drag(let input):
            update(env, input)
        case .up(let input):
            update(env, input)
            guard let c = candidate else { return }
            let count = env.model.allEntities.filter { $0.content.cabinet != nil }.count
            var entity = Entity(name: "\(c.spec.kind.title) \(count + 1)", transform: c.transform, content: .parametric(.cabinet(c.spec)))
            entity.links.host = hostWall
            let ctx = env.context
            env.document.perform("Cabinet") { tx in tx.insert(entity, parent: ctx) }
            env.selection = [.entity(entity.id)]
        case .key(.escape, _):
            candidate = nil
            env.clearOverlay()
        default:
            break
        }
    }

    private func update(_ env: ToolEnvironment, _ input: ToolInput) {
        let d = env.defaults
        var spec = CabinetSpec(kind: d.cabinetKind, width: d.cabinetWidth)
        spec.baseZ = 0
        let snap = Inference.snap(input, in: env)
        hostWall = nil
        let level = env.activeLevel.elevation
        var origin = Vec3(snap.point.x, snap.point.y, level)
        var angle = 0.0     // cabinet front faces −y in local space; rotate so the back meets the wall

        // Wall under the cursor (or the one the snapped point lies on).
        if let hit = snap.hit, let wallEntity = env.model[hit.entity], let wall = wallEntity.content.wall {
            hostWall = wallEntity.id
            let world = env.model.worldTransform(of: hit.entity)
            let local = world.inverse.apply(toPoint: hit.point)
            if let loc = WallGenerator.locate(local.xy, on: wall) {
                let (a, b) = wall.segment(loc.segment)
                let dir = (b - a).normalized, n = dir.perpendicular
                let (oL, oR) = wall.faceOffsets
                // Which face is the cursor on? Perpendicular sign tells left/right.
                let onLeft = loc.perpendicular >= 0
                let faceOffset = onLeft ? oL : oR
                let outward = onLeft ? n : -n            // from the wall into the room
                let faceLocal = a + dir * loc.distance + n * faceOffset
                // Local cabinet x runs along the wall; back (+y local) against the face means
                // local +y = −outward, so the cabinet's x axis is dir (or −dir) such that x × y = z.
                let xAxis = Vec2(-outward.y, outward.x)   // outward rotated −90° so that x × (−outward) = +z
                let xWorld = world.apply(toVector: Vec3(xAxis.x, xAxis.y, 0)).xy.normalized
                angle = atan2(xWorld.y, xWorld.x)
                let faceWorld = world.apply(toPoint: Vec3(faceLocal.x, faceLocal.y, wall.baseZ)).xy
                // Cabinet spans [s, s + width] along the wall; centre on the cursor, then snap to neighbours.
                var s = -spec.width / 2
                let neighbours = env.model.allEntities.compactMap { e -> (Double, Double)? in
                    guard let c = e.content.cabinet else { return nil }
                    let t = env.model.worldTransform(of: e.id)
                    let o = t.apply(toPoint: .zero).xy, x1 = t.apply(toPoint: Vec3(c.width, 0, 0)).xy
                    let p0 = (o - faceWorld).dot(xWorld), p1 = (x1 - faceWorld).dot(xWorld)
                    // Only cabinets along this wall line (back within 50 mm of the face).
                    let off = abs((o - faceWorld).dot(Vec2(-xWorld.y, xWorld.x)) - c.depth)
                    return off < 60 ? (min(p0, p1), max(p0, p1)) : nil
                }
                for (p0, p1) in neighbours {
                    if abs(s - p1) < 300 { s = p1 }               // butt against its right end
                    else if abs(s + spec.width - p0) < 300 { s = p0 - spec.width }
                }
                let backOrigin = faceWorld + xWorld * s
                let yWorld = Vec2(-xWorld.y, xWorld.x)       // local +y in world
                origin = Vec3(backOrigin.x - yWorld.x * spec.depth, backOrigin.y - yWorld.y * spec.depth, level)
            }
        }
        let transform = Transform.translation(origin) * Transform.rotation(angle: angle, axis: .unitZ)
        candidate = (spec, transform)
        // Preview: footprint outline and carcass box edges.
        let fp = spec.footprint.outer
        let zTop = spec.topZ
        env.setOverlay { o in
            let col = SIMD4<Float>(0.0, 0.55, 1.0, 1)
            for i in fp.indices {
                let a = transform.apply(toPoint: Vec3(fp[i].x, fp[i].y, 0)), b = transform.apply(toPoint: Vec3(fp[(i + 1) % fp.count].x, fp[(i + 1) % fp.count].y, 0))
                o.lines.append(RenderOverlay.Line(a, b, color: col, width: 2))
                o.lines.append(RenderOverlay.Line(Vec3(a.x, a.y, a.z + zTop), Vec3(b.x, b.y, b.z + zTop), color: col, width: 1))
                o.lines.append(RenderOverlay.Line(a, Vec3(a.x, a.y, a.z + zTop), color: col, width: 1))
            }
        }
        env.valueHint = "\(spec.kind.title) \(Int(spec.width)) × \(Int(spec.depth)) × \(Int(spec.topZ)) mm"
    }
}
