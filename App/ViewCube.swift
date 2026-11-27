import BriscadCore
import BriscadGeometry
import BriscadModel
import BriscadRender
import BriscadTools
import SwiftUI

/// A small cube in the viewport corner that turns with the camera (Fusion's ViewCube):
/// click a face for that standard view; the buttons below give the home (iso) view and
/// "look at" the selection.
struct ViewCube: View {
    let env: ToolEnvironment
    let aspect: Double
    @State private var lastDrag: CGSize = .zero

    private struct Face { var normal: Vec3; var label: String }
    private let faces: [Face] = [
        Face(normal: Vec3(0, 0, 1), label: "TOPP"), Face(normal: Vec3(0, 0, -1), label: "BUNN"),
        Face(normal: Vec3(0, -1, 0), label: "SØR"), Face(normal: Vec3(0, 1, 0), label: "NORD"),
        Face(normal: Vec3(1, 0, 0), label: "ØST"), Face(normal: Vec3(-1, 0, 0), label: "VEST"),
    ]

    private var basis: (right: Vec3, up: Vec3, toEye: Vec3) {
        let f = env.camera.forward.normalized
        var right = f.cross(Vec3(0, 0, 1))
        if right.length < 1e-6 { right = Vec3(cos(env.camera.yaw), sin(env.camera.yaw), 0) }
        right = right.normalized
        return (right, right.cross(f).normalized, -f)
    }

    /// Corners of a face (unit cube centred on the origin), projected to the 90 × 90 canvas.
    private func polygon(_ n: Vec3, size: CGFloat) -> [CGPoint] {
        let b = basis
        let u = abs(n.z) > 0.5 ? Vec3(1, 0, 0) : Vec3(0, 0, 1)
        let v = n.cross(u)
        let c0: Vec3 = n + u + v, c1: Vec3 = n - u + v, c2: Vec3 = n - u - v, c3: Vec3 = n + u - v
        let s: Double = Double(size) * 0.3
        let half: Double = Double(size) / 2
        return [c0, c1, c2, c3].map { (p: Vec3) -> CGPoint in
            let x: Double = half + p.dot(b.right) * s
            let y: Double = half - p.dot(b.up) * s
            return CGPoint(x: x, y: y)
        }
    }

    var body: some View {
        let size: CGFloat = 90
        let b = basis
        let visible = faces.filter { $0.normal.dot(b.toEye) > 0.02 }.sorted { $0.normal.dot(b.toEye) < $1.normal.dot(b.toEye) }
        VStack(spacing: 4) {
            Canvas { ctx, _ in
                for face in visible {
                    let pts = polygon(face.normal, size: size)
                    var path = Path(); path.addLines(pts); path.closeSubpath()
                    let shade = 0.82 + 0.15 * face.normal.dot(b.toEye)
                    ctx.fill(path, with: .color(Color(white: shade).opacity(0.92)))
                    ctx.stroke(path, with: .color(.gray), lineWidth: 1)
                    let c = pts.reduce(CGPoint.zero) { CGPoint(x: $0.x + $1.x / 4, y: $0.y + $1.y / 4) }
                    if face.normal.dot(b.toEye) > 0.35 {
                        ctx.draw(Text(face.label).font(.system(size: 9, weight: .semibold)).foregroundStyle(.black.opacity(0.75)), at: c)
                    }
                }
            }
            .frame(width: size, height: size)
            .contentShape(Rectangle())
            // Drag the cube to orbit; click a face for that view, near a corner for the
            // oblique view from that corner.
            .gesture(DragGesture(minimumDistance: 3)
                .onChanged { g in
                    let dx = g.translation.width - lastDrag.width, dy = g.translation.height - lastDrag.height
                    lastDrag = g.translation
                    var cam = env.camera
                    cam.eyeLevel = false
                    cam.orbit(deltaYaw: Double(dx) * 0.012, deltaPitch: Double(dy) * 0.012)
                    env.pendingCamera = cam
                }
                .onEnded { _ in lastDrag = .zero })
            .simultaneousGesture(SpatialTapGesture().onEnded { tap in
                if let corner = corner(near: tap.location, size: size) { look(along: -corner.normalized, oblique: true); return }
                for face in visible.reversed() {
                    var path = Path(); path.addLines(polygon(face.normal, size: size)); path.closeSubpath()
                    if path.contains(tap.location) { look(along: -face.normal); return }
                }
            })
            HStack(spacing: 4) {
                Button { home() } label: { Image(systemName: "house") }.help("Hjem: skråbilde fra sør-vest")
                Button { lookAtSelection() } label: { Image(systemName: "scope") }
                    .help("Se på valgt flate rett forfra, eller zoom til valgte objekter")
                    .disabled(env.selection.isEmpty)
            }
            .buttonStyle(.borderless)
            .controlSize(.small)
        }
        .padding(6)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
    }

    /// A visible cube corner within 9 pt of the tap (as a direction from the cube's centre).
    private func corner(near p: CGPoint, size: CGFloat) -> Vec3? {
        let b = basis
        let s: Double = Double(size) * 0.3, half: Double = Double(size) / 2
        var best: (Vec3, Double)? = nil
        for x in [-1.0, 1.0] { for y in [-1.0, 1.0] { for z in [-1.0, 1.0] {
            let c = Vec3(x, y, z)
            guard c.dot(b.toEye) > 0.3 else { continue }
            let q = CGPoint(x: half + c.dot(b.right) * s, y: half - c.dot(b.up) * s)
            let d = Double(hypot(q.x - p.x, q.y - p.y))
            if d < 9, best == nil || d < best!.1 { best = (c, d) }
        } } }
        return best?.0
    }

    private func look(along forward: Vec3, oblique: Bool = false) {
        var cam = env.camera
        cam.eyeLevel = false
        if oblique {
            cam.yaw = atan2(-forward.x, forward.y)
            cam.pitch = -asin(max(-1, min(1, forward.normalized.z)))
            env.pendingCamera = cam
            return
        }
        if abs(forward.z) > 0.9 {
            cam.pitch = forward.z < 0 ? .pi / 2 - 0.001 : -(.pi / 2 - 0.001)
        } else {
            cam.pitch = 0
            cam.yaw = atan2(-forward.x, forward.y)
        }
        env.pendingCamera = cam
    }

    private func home() {
        var cam = env.camera
        cam.eyeLevel = false
        cam.yaw = -.pi / 4
        cam.pitch = 0.5
        let box = env.model.bounds
        if !box.isEmpty { cam.frame(box, aspect: aspect) }
        env.pendingCamera = cam
    }

    /// Looks straight at a selected face, or frames the selected objects.
    private func lookAtSelection() {
        var cam = env.camera
        cam.eyeLevel = false
        for item in env.selection {
            if case .face(let e, let f) = item, let entity = env.model[e], entity.geometry.faces[f] != nil {
                let world = env.model.worldTransform(of: e)
                let (plane, poly) = entity.geometry.polygon(of: f)
                let c2 = poly.outer.reduce(Vec2.zero, +) / Double(max(1, poly.outer.count))
                let centre = world.apply(toPoint: plane.to3D(c2))
                var n = world.apply(toNormal: plane.normal).normalized
                if n.dot(cam.position - centre) < 0 { n = -n }
                cam.target = centre
                if abs(n.z) > 0.9 { cam.pitch = n.z > 0 ? .pi / 2 - 0.001 : -(.pi / 2 - 0.001) } else { cam.pitch = 0; cam.yaw = atan2(n.x, -n.y) }
                env.pendingCamera = cam
                return
            }
        }
        var box = BBox.empty
        for id in env.selection.entities { let b = env.model.worldBounds(of: id); if !b.isEmpty { box.expand(b.min); box.expand(b.max) } }
        guard !box.isEmpty else { return }
        cam.frame(box, aspect: aspect)
        env.pendingCamera = cam
    }
}
