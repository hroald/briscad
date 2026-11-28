import BriscadCore
import BriscadGeometry
import BriscadModel
import BriscadRender

@MainActor
public final class LineTool: Tool {
    public let id = ToolID.line
    private var anchor: Vec3?
    private var lastSnap: Snap?
    private var lockedAxis: Axis?
    /// Direction of a parallel/perpendicular inference, held while shift is down.
    private var lockedDirection: Vec3?

    public init() {}

    public func activate(_ env: ToolEnvironment) {
        env.status = "Klikk startpunktet."
    }

    public func deactivate(_ env: ToolEnvironment) {
        anchor = nil
    }

    public func handle(_ event: ToolEvent, _ env: ToolEnvironment) {
        switch event {
        case .move(let input), .drag(let input):
            let shift = input.modifiers.contains(.shift)
            let snap = Inference.snap(input, in: env, anchor: anchor,
                                      lockedAxis: shift && lockedDirection == nil ? (lockedAxis ?? currentAxis()) : nil,
                                      lockedDirection: shift ? lockedDirection : nil)
            lastSnap = snap
            if case .axis(let a) = snap.kind { lockedAxis = a; lockedDirection = nil }
            else if let d = snap.direction, snap.kind == .parallel || snap.kind == .perpendicular { lockedDirection = d; lockedAxis = nil }
            else if !shift { lockedAxis = nil; lockedDirection = nil }
            draw(env, snap)
        case .up(let input):
            let snap = lastSnap ?? Inference.snap(input, in: env, anchor: anchor)
            if let a = anchor {
                commit(env, from: a, to: snap.point)
            } else {
                anchor = snap.point
                env.status = "Klikk sluttpunktet, eller skriv inn en lengde."
            }
            draw(env, snap)
        case .typed(let text):
            guard let a = anchor, let s = lastSnap, let length = LengthFormatter.parse(text) else { return }
            let d = s.point - a
            guard !d.isZeroLength else { return }
            commit(env, from: a, to: a + d.normalized * length)
            if let s = lastSnap { draw(env, s) }
        case .key(.escape, _):
            anchor = nil
            lockedAxis = nil
            env.clearOverlay()
            env.status = "Klikk startpunktet."
        case .key(let key, _):
            switch key {
            case .arrowRight: lockedAxis = .x
            case .arrowLeft: lockedAxis = .y
            case .arrowUp: lockedAxis = .z
            default: break
            }
        default:
            break
        }
    }

    private func currentAxis() -> Axis? {
        guard let a = anchor, let s = lastSnap else { return nil }
        let d = (s.point - a)
        guard !d.isZeroLength else { return nil }
        let n = d.normalized
        let ax = abs(n.x), ay = abs(n.y), az = abs(n.z)
        return ax >= ay && ax >= az ? .x : (ay >= az ? .y : .z)
    }

    private func commit(_ env: ToolEnvironment, from a: Vec3, to b: Vec3) {
        guard !a.isApproximately(b) else { return }
        let la = env.toLocal(a), lb = env.toLocal(b)
        let ctx = env.context
        env.document.perform("Line") { tx in
            tx.modifyGeometry(ctx) { $0.addLine(from: la, to: lb) }
        }
        anchor = b
        env.status = "Klikk neste punkt, eller skriv inn en lengde. Esc avslutter."
    }

    private func draw(_ env: ToolEnvironment, _ snap: Snap) {
        env.setOverlay { o in
            env.drawSnap(snap, into: &o)
            if let a = anchor {
                let c: SIMD4<Float> = lockedAxis.map { axis in
                    switch axis { case .x: env.style.axisX; case .y: env.style.axisY; case .z: env.style.axisZ }
                } ?? SIMD4(0.1, 0.1, 0.1, 1)
                o.lines.append(RenderOverlay.Line(a, snap.point, color: c, width: 2))
                o.points.append(RenderOverlay.Point(a, color: SIMD4(0.1, 0.1, 0.1, 1), size: 6))
            }
        }
        if let a = anchor {
            env.valueHint = "Lengde " + LengthFormatter.string(a.distance(to: snap.point))
        } else {
            env.valueHint = snap.label
        }
    }
}
