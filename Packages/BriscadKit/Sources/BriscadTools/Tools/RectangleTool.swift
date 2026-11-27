import BriscadCore
import BriscadGeometry
import BriscadModel
import BriscadRender

@MainActor
public final class RectangleTool: Tool {
    public let id = ToolID.rectangle
    private var anchor: Vec3?
    private var plane: Plane?
    private var u = Vec3.unitX, v = Vec3.unitY
    private var corner: Vec3?
    private var lastSnap: Snap?

    public init() {}

    public func activate(_ env: ToolEnvironment) { env.status = "Click the first corner." }
    public func deactivate(_ env: ToolEnvironment) { anchor = nil }

    public func handle(_ event: ToolEvent, _ env: ToolEnvironment) {
        switch event {
        case .move(let input), .drag(let input):
            let snap = Inference.snap(input, in: env, anchor: nil, plane: plane)
            lastSnap = snap
            if let a = anchor, let plane {
                corner = plane.project(snap.point)
                draw(env, snap, from: a, to: corner!)
                let d = corner! - a
                env.valueHint = "\(LengthFormatter.string(abs(d.dot(u)))); \(LengthFormatter.string(abs(d.dot(v))))"
            } else {
                env.setOverlay { env.drawSnap(snap, into: &$0) }
                env.valueHint = snap.label
            }
        case .up(let input):
            let snap = lastSnap ?? Inference.snap(input, in: env, anchor: nil, plane: plane)
            if anchor == nil {
                start(env, snap)
            } else if let a = anchor, let plane {
                finish(env, from: a, to: plane.project(snap.point))
            }
        case .typed(let text):
            guard let a = anchor, let c = corner else { return }
            let parts = text.split(whereSeparator: { $0 == ";" || $0 == "," }).map { LengthFormatter.parse(String($0)) }
            guard parts.count == 2, let w = parts[0], let h = parts[1] else { return }
            let d = c - a
            let sw = d.dot(u) < 0 ? -1.0 : 1.0, sh = d.dot(v) < 0 ? -1.0 : 1.0
            finish(env, from: a, to: a + u * (w * sw) + v * (h * sh))
        case .key(.escape, _):
            anchor = nil
            plane = nil
            env.clearOverlay()
            env.status = "Click the first corner."
        default:
            break
        }
    }

    private func start(_ env: ToolEnvironment, _ snap: Snap) {
        anchor = snap.point
        var p = Plane(origin: snap.point, normal: .unitZ)
        if let hit = snap.hit, hit.kind == .face, let f = hit.face, let g = env.model[hit.entity]?.geometry {
            let world = env.model.worldTransform(of: hit.entity)
            let local = g.plane(of: f)
            p = Plane(origin: snap.point, normal: world.apply(toNormal: local.normal))
        }
        plane = p
        if abs(p.normal.z) > 0.9 {
            u = .unitX
            v = .unitY
        } else {
            u = Vec3.unitZ.cross(p.normal).normalized
            v = p.normal.cross(u).normalized
        }
        env.status = "Click the opposite corner, or type width;depth."
    }

    private func finish(_ env: ToolEnvironment, from a: Vec3, to c: Vec3) {
        let d = c - a
        let du = d.dot(u), dv = d.dot(v)
        guard abs(du) > Tolerance.length, abs(dv) > Tolerance.length else { return }
        let corners = [a, a + u * du, a + u * du + v * dv, a + v * dv].map { env.toLocal($0) }
        let ctx = env.context
        env.document.perform("Rectangle") { tx in
            tx.modifyGeometry(ctx) { $0.addPolygon(corners) }
        }
        anchor = nil
        plane = nil
        corner = nil
        env.clearOverlay()
        env.status = "Click the first corner."
    }

    private func draw(_ env: ToolEnvironment, _ snap: Snap, from a: Vec3, to c: Vec3) {
        let d = c - a
        let du = d.dot(u), dv = d.dot(v)
        let pts = [a, a + u * du, a + u * du + v * dv, a + v * dv]
        env.setOverlay { o in
            env.drawSnap(snap, into: &o)
            let col = SIMD4<Float>(0.1, 0.1, 0.1, 1)
            for i in 0..<4 { o.lines.append(RenderOverlay.Line(pts[i], pts[(i + 1) % 4], color: col, width: 2)) }
        }
    }
}
