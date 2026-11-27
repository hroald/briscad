import BriscadCore
import BriscadGeometry
import BriscadRender
import Foundation

/// Stands the camera where a person would: click a spot on a floor to put the eye there
/// (at the person's eye height), drag to choose where to look. Afterwards a drag looks
/// around and scrolling walks; the orbit tool or "Vis alt" leaves eye level again.
@MainActor
public final class EyeLevelTool: Tool {
    public let id = ToolID.eyeLevel
    private var spot: Vec3?

    public init() {}

    public func activate(_ env: ToolEnvironment) {
        env.status = "Klikk der personen står (dra for å velge synsretning). Deretter: dra for å se rundt, rull for å gå."
    }
    public func deactivate(_ env: ToolEnvironment) { spot = nil; env.clearOverlay() }

    private func eyeHeight(_ env: ToolEnvironment) -> Double { max(200, env.defaults.personHeight - 120) }

    public func handle(_ event: ToolEvent, _ env: ToolEnvironment) {
        switch event {
        case .move(let input):
            let snap = Inference.snap(input, in: env, anchor: nil)
            env.setOverlay { o in
                env.drawSnap(snap, into: &o)
                // A stick figure's height at the cursor.
                let top = snap.point + Vec3(0, 0, env.defaults.personHeight)
                o.lines.append(RenderOverlay.Line(snap.point, top, color: SIMD4(0.1, 0.5, 0.9, 1), width: 2))
                o.points.append(RenderOverlay.Point(top, color: SIMD4(0.1, 0.5, 0.9, 1), size: 8))
            }
            env.valueHint = "Øyehøyde " + LengthFormatter.string(eyeHeight(env))
        case .down(let input):
            spot = Inference.snap(input, in: env, anchor: nil).point
        case .drag(let input):
            guard let s = spot else { return }
            let p = Inference.snap(input, in: env, anchor: s).point
            env.setOverlay { o in
                o.lines.append(RenderOverlay.Line(s, Vec3(p.x, p.y, s.z), color: SIMD4(0.1, 0.5, 0.9, 1), width: 2))
            }
        case .up(let input):
            let s = spot ?? Inference.snap(input, in: env, anchor: nil).point
            let p = Inference.snap(input, in: env, anchor: s).point
            let eye = s + Vec3(0, 0, eyeHeight(env))
            var cam = env.camera
            let towards = Vec2(p.x - s.x, p.y - s.y).length > 50 ? Vec3(p.x, p.y, eye.z) : nil
            cam.standAt(eye: eye, towards: towards)
            env.pendingCamera = cam
            // Inside the house the interior cut would remove everything above 1.4 m.
            env.interiorView = false
            env.clearOverlay()
            spot = nil
            env.status = "Høyreklikk-dra (eller Velg + dra) for å se rundt, rull for å gå. Klikk et nytt sted for å flytte personen; «Vis alt» går ut av øyehøyde."
        case .key(.escape, _):
            env.setTool(.select)
        default:
            break
        }
    }
}
