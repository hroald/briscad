import BriscadCore
import BriscadGeometry
import BriscadModel
import BriscadRender

/// Places a section plane on the clicked face, cutting away the side facing the camera.
/// Alt-click flips it; a typed distance moves it further into the model; Esc removes it.
@MainActor
public final class SectionPlaneTool: Tool {
    public let id = ToolID.sectionPlane
    public init() {}

    public func activate(_ env: ToolEnvironment) {
        env.status = env.sectionPlane == nil ? "Klikk en flate for å snitte modellen der." : "Klikk en ny flate, skriv en avstand for å flytte snittet, Esc fjerner det."
    }
    public func deactivate(_ env: ToolEnvironment) {}

    public func handle(_ event: ToolEvent, _ env: ToolEnvironment) {
        switch event {
        case .move(let input):
            guard let hit = Picker.pick(input, in: env), let n = Picker.hitNormal(hit.entity, model: env.model, ray: input.ray) else { env.clearOverlay(); return }
            let facing = n.dot(input.ray.direction) < 0 ? n : -n
            env.setOverlay { o in
                // A square marker on the face, 1 m across.
                let u: Vec3 = facing.anyPerpendicular.normalized * 500
                let v: Vec3 = facing.cross(u).normalized * 500
                let c: Vec3 = hit.point + facing * 5
                let p0: Vec3 = c + u + v, p1: Vec3 = c - u + v, p2: Vec3 = c - u - v, p3: Vec3 = c + u - v
                let pts: [Vec3] = [p0, p1, p2, p3]
                for i in 0..<4 { o.lines.append(RenderOverlay.Line(pts[i], pts[(i + 1) % 4], color: SIMD4(0.9, 0.3, 0.1, 1), width: 2)) }
            }
        case .up(let input):
            guard let hit = Picker.pick(input, in: env), let n = Picker.hitNormal(hit.entity, model: env.model, ray: input.ray) else { return }
            var facing = n.dot(input.ray.direction) < 0 ? n : -n
            if input.modifiers.contains(.option) { facing = -facing }
            env.sectionPlane = SectionPlane(point: hit.point + facing * 5, normal: facing)
            env.clearOverlay()
            env.status = "Snitt plassert. Skriv en avstand for å flytte det innover, Esc fjerner det."
        case .typed(let text):
            guard var plane = env.sectionPlane, let d = LengthFormatter.parse(text) else { return }
            plane.point = plane.point - plane.normal * d
            env.sectionPlane = plane
        case .key(.escape, _):
            env.sectionPlane = nil
            env.status = "Snittet er fjernet."
        default:
            break
        }
    }
}
