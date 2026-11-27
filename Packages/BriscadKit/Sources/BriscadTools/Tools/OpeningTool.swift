import BriscadCore
import BriscadGeometry
import BriscadModel
import BriscadParametric
import BriscadRender

/// Places a door or window in the wall under the cursor.
@MainActor
public final class OpeningTool: Tool {
    public let id: ToolID
    private let kind: WallOpening.Kind
    private var candidate: (entity: EntityID, opening: WallOpening)?

    public init(kind: WallOpening.Kind) {
        self.kind = kind
        self.id = kind == .door ? .door : .window
    }

    public func activate(_ env: ToolEnvironment) { env.status = "Move over a wall and click to place a \(kind == .door ? "door" : "window")." }
    public func deactivate(_ env: ToolEnvironment) { candidate = nil }

    public func handle(_ event: ToolEvent, _ env: ToolEnvironment) {
        switch event {
        case .move(let input), .drag(let input):
            update(env, input)
        case .up(let input):
            update(env, input)
            guard let c = candidate, let e = env.model[c.entity], var spec = e.content.wall else { return }
            spec.openings.append(c.opening)
            env.document.perform(kind == .door ? "Door" : "Window") { tx in tx.setContent(c.entity, .parametric(.wall(spec))) }
            env.selection = [.entity(c.entity)]
        case .key(.escape, _):
            candidate = nil
            env.clearOverlay()
        default:
            break
        }
    }

    private func update(_ env: ToolEnvironment, _ input: ToolInput) {
        candidate = nil
        guard let hit = Picker.pick(input, in: env), hit.kind == .entity || (hit.kind == .vertex && hit.vertex == nil),
              let e = env.model[hit.entity], let spec = e.content.wall else {
            env.clearOverlay()
            env.valueHint = ""
            return
        }
        let world = env.model.worldTransform(of: hit.entity)
        let local = world.inverse.apply(toPoint: hit.point)
        guard let loc = WallGenerator.locate(local.xy, on: spec) else { return }
        let d = env.defaults
        let width = kind == .door ? d.doorWidth : d.windowWidth
        let height = kind == .door ? d.doorHeight : d.windowHeight
        let sill = kind == .door ? 0 : d.windowSill
        let len = spec.segmentLength(loc.segment)
        let offset = min(max(loc.distance - width / 2, 0), max(0, len - width))
        let opening = WallOpening(kind: kind, segment: loc.segment, offset: offset, width: width, height: height, sill: sill,
                                  hinge: d.doorHinge, opensToLeft: d.doorOpensToLeft)
        candidate = (hit.entity, opening)

        // Preview rectangle on the wall's left face.
        let (a, b) = spec.segment(loc.segment)
        let dir = (b - a).normalized
        let n = dir.perpendicular
        let (oL, oR) = spec.faceOffsets
        let z0 = spec.baseZ + sill, z1 = z0 + height
        let c0 = a + dir * offset, c1 = c0 + dir * width
        func w(_ p: Vec2, _ z: Double) -> Vec3 { world.apply(toPoint: Vec3(p.x, p.y, z)) }
        let col = SIMD4<Float>(0.0, 0.55, 1.0, 1)
        env.setOverlay { o in
            for off in [oL, oR] {
                let p0 = c0 + n * off, p1 = c1 + n * off
                o.lines.append(RenderOverlay.Line(w(p0, z0), w(p1, z0), color: col, width: 2))
                o.lines.append(RenderOverlay.Line(w(p1, z0), w(p1, z1), color: col, width: 2))
                o.lines.append(RenderOverlay.Line(w(p1, z1), w(p0, z1), color: col, width: 2))
                o.lines.append(RenderOverlay.Line(w(p0, z1), w(p0, z0), color: col, width: 2))
            }
        }
        env.valueHint = "\(LengthFormatter.string(width)) × \(LengthFormatter.string(height)) at \(LengthFormatter.string(offset))"
    }
}
