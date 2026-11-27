import BriscadCore
import BriscadGeometry
import BriscadModel
import BriscadRender
import Foundation

/// Manipulator for the selected objects (Fusion-style): three axis arrows to move along x, y
/// or z and a ring to turn about the vertical axis through the selection's centre.
@MainActor
struct Gizmo {
    enum Handle: Equatable { case axis(Int), ring }
    static let axes: [Vec3] = [Vec3(1, 0, 0), Vec3(0, 1, 0), Vec3(0, 0, 1)]

    /// Centre (bottom middle of the selection bounds) and size in world units (~90 px).
    static func frame(_ env: ToolEnvironment) -> (centre: Vec3, size: Double)? {
        let ids = env.selection.entities
        guard !ids.isEmpty else { return nil }
        var box = BBox.empty
        for id in ids { let b = env.model.worldBounds(of: id); if !b.isEmpty { box.expand(b.min); box.expand(b.max) } }
        guard !box.isEmpty else { return nil }
        let c = Vec3(box.center.x, box.center.y, box.min.z)
        return (c, env.worldPerPixel(at: c) * 90)
    }

    static func ringPoints(_ c: Vec3, _ r: Double) -> [Vec3] {
        (0...40).map { k in let t = Double(k) / 40 * 2 * .pi; return c + Vec3(cos(t), sin(t), 0) * r }
    }

    static func draw(_ env: ToolEnvironment, into o: inout RenderOverlay, active: Handle? = nil) {
        guard let (c, s) = frame(env) else { return }
        let colours: [SIMD4<Float>] = [env.style.axisX, env.style.axisY, env.style.axisZ]
        for (k, a) in axes.enumerated() {
            let w: Float = active == .axis(k) ? 5 : 3
            let tip = c + a * s
            o.lines.append(RenderOverlay.Line(c, tip, color: colours[k], width: w))
            // Arrow head: two short barbs.
            let side = (k == 2 ? Vec3(1, 0, 0) : Vec3(0, 0, 1)) * (s * 0.12)
            o.lines.append(RenderOverlay.Line(tip, tip - a * (s * 0.2) + side, color: colours[k], width: w))
            o.lines.append(RenderOverlay.Line(tip, tip - a * (s * 0.2) - side, color: colours[k], width: w))
        }
        let ring = ringPoints(c, s * 0.75)
        let rc = SIMD4<Float>(0.95, 0.7, 0.1, 1)
        for i in 0..<(ring.count - 1) { o.lines.append(RenderOverlay.Line(ring[i], ring[i + 1], color: rc, width: active == .ring ? 4 : 2)) }
    }

    /// The handle under the cursor, if any (within 8 px).
    static func handle(at screen: Vec2, _ env: ToolEnvironment) -> Handle? {
        guard let (c, s) = frame(env), let pc = env.project(c) else { return nil }
        func segDist(_ a: Vec2, _ b: Vec2) -> Double {
            let d = b - a, l2 = d.dot(d)
            let t = l2 < 1e-9 ? 0 : min(1, max(0, (screen - a).dot(d) / l2))
            return screen.distance(to: a + d * t)
        }
        var best: (Handle, Double)? = nil
        for (k, a) in axes.enumerated() {
            guard let pt = env.project(c + a * s) else { continue }
            let d = segDist(pc, pt)
            if d < 8, best == nil || d < best!.1 { best = (.axis(k), d) }
        }
        let ring = ringPoints(c, s * 0.75).compactMap { env.project($0) }
        if ring.count > 1 {
            for i in 0..<(ring.count - 1) {
                let d = segDist(ring[i], ring[i + 1])
                if d < 8, best == nil || d < best!.1 { best = (.ring, d) }
            }
        }
        return best?.0
    }

    /// Position along an axis through `c` closest to the ray.
    static func param(on axis: Vec3, through c: Vec3, ray: Ray) -> Double {
        let d = ray.direction, w0 = c - ray.origin
        let b = axis.dot(d), cc = d.dot(d), dd = axis.dot(w0), e = d.dot(w0)
        let den = cc - b * b
        return abs(den) < 1e-9 ? 0 : (b * e - cc * dd) / den
    }

    /// Angle of the ray's hit on the horizontal plane through `c`.
    static func angle(around c: Vec3, ray: Ray) -> Double? {
        guard let t = Plane(origin: c, normal: .unitZ).intersect(ray) else { return nil }
        let p = ray.point(at: t)
        return atan2(p.y - c.y, p.x - c.x)
    }

    /// Applies a world-space transform to the selected entities in one undo step.
    static func apply(_ world: Transform, name: String, _ env: ToolEnvironment) {
        let ids = env.selection.entities
        let model = env.model
        env.document.perform(name) { tx in
            for id in ids {
                guard let e = model[id] else { continue }
                let parent = e.parent.map { model.worldTransform(of: $0) } ?? .identity
                tx.setTransform(id, parent.inverse * world * parent * e.transform)
            }
        }
    }
}
