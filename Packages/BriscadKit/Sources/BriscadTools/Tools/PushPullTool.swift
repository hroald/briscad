import BriscadCore
import BriscadGeometry
import BriscadModel
import BriscadRender

@MainActor
public final class PushPullTool: Tool {
    public let id = ToolID.pushPull
    private struct Active {
        var entity: EntityID
        var face: SketchMesh.FaceID
        var start: Vec3        // world
        var normal: Vec3       // world, unit
        var downScreen: Vec2
        var distance: Double = 0
        var sticky = false     // click-move-click mode
    }
    private var active: Active?
    private var hoverFace: (EntityID, SketchMesh.FaceID)?

    public init() {}

    public func activate(_ env: ToolEnvironment) { env.status = "Klikk en flate og dra, eller klikk, flytt og klikk igjen." }
    public func deactivate(_ env: ToolEnvironment) { active = nil }

    public func handle(_ event: ToolEvent, _ env: ToolEnvironment) {
        switch event {
        case .move(let input), .drag(let input):
            if active != nil {
                updateDistance(env, input)
            } else {
                let hit = Picker.pick(input, in: env)
                if let hit, hit.kind == .face, let f = hit.face {
                    hoverFace = (hit.entity, f)
                    env.setOverlay { $0.faceHighlights.append(.init(entity: hit.entity, face: f, color: SIMD4(0.0, 0.55, 1.0, 0.25))) }
                } else {
                    hoverFace = nil
                    env.clearOverlay()
                }
            }
        case .down(let input):
            if active == nil {
                let hit = Picker.pick(input, in: env)
                guard let hit, hit.kind == .face, let f = hit.face, let g = env.model[hit.entity]?.geometry else { return }
                let world = env.model.worldTransform(of: hit.entity)
                let n = world.apply(toNormal: g.plane(of: f).normal)
                active = Active(entity: hit.entity, face: f, start: hit.point, normal: n, downScreen: input.screen)
                env.status = "Dra eller flytt for å sette avstanden, eller skriv den inn."
            }
        case .up(let input):
            guard var a = active else { return }
            if a.sticky {
                updateDistance(env, input)
                commit(env)
            } else if input.screen.distance(to: a.downScreen) > 3 {
                updateDistance(env, input)
                commit(env)
            } else {
                a.sticky = true
                active = a
            }
        case .typed(let text):
            guard var a = active, let d = LengthFormatter.parse(text) else { return }
            // Keep the sign of the current drag direction.
            a.distance = a.distance < 0 ? -d : d
            active = a
            commit(env)
        case .key(.escape, _):
            active = nil
            env.clearOverlay()
        default:
            break
        }
    }

    private func updateDistance(_ env: ToolEnvironment, _ input: ToolInput) {
        guard var a = active else { return }
        let line = Segment(a.start, a.start + a.normal)
        guard let (s, _) = line.closestParameters(toLine: input.ray) else { return }
        a.distance = s
        active = a
        preview(env)
    }

    private func preview(_ env: ToolEnvironment) {
        guard let a = active, let entity = env.model[a.entity] else { return }
        var g = entity.geometry
        g.pushPull(a.face, distance: a.distance)
        let r = g.renderable()
        env.setOverlay { o in
            o.previews[a.entity] = RenderOverlay.Preview(mesh: r.mesh, edges: r.edgeSegments.map { ($0.1, $0.2) })
            o.lines.append(RenderOverlay.Line(a.start, a.start + a.normal * a.distance, color: SIMD4(0.1, 0.1, 0.1, 1), width: 2))
        }
        env.valueHint = "Avstand " + LengthFormatter.string(a.distance)
    }

    private func commit(_ env: ToolEnvironment) {
        guard let a = active else { return }
        active = nil
        env.clearOverlay()
        guard abs(a.distance) > Tolerance.length else { return }
        env.document.perform("Push/Pull") { tx in
            tx.modifyGeometry(a.entity) { $0.pushPull(a.face, distance: a.distance) }
        }
        env.status = "Klikk en flate og dra, eller klikk, flytt og klikk igjen."
    }
}
