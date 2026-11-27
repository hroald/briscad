import BriscadCore
import BriscadGeometry
import simd

/// Orbit camera, Z up (architectural convention, matches SketchUp's blue axis).
public struct Camera: Sendable, Equatable {
    public var target: Vec3 = Vec3(2000, 1500, 0)
    public var distance: Double = 12000
    /// Rotation about Z, radians. 0 looks along +Y.
    public var yaw: Double = -0.6
    /// Elevation above the XY plane, radians.
    public var pitch: Double = 0.45
    public var fovY: Double = 40 * .pi / 180
    public var isPerspective: Bool = true
    /// Eye-level mode: the camera stands at a person's eye height; dragging looks around
    /// from the eye instead of orbiting the target, and zooming walks forward.
    public var eyeLevel: Bool = false

    public init() {}

    public static let minPitch = -.pi / 2 + 0.01
    public static let maxPitch = .pi / 2 - 0.01

    /// Unit vector from target towards the eye.
    public var eyeDirection: Vec3 {
        Vec3(sin(yaw) * cos(pitch), -cos(yaw) * cos(pitch), sin(pitch))
    }

    public var position: Vec3 { target + eyeDirection * distance }
    public var forward: Vec3 { -eyeDirection }
    public var right: Vec3 { forward.cross(.unitZ).normalized }
    public var up: Vec3 { right.cross(forward).normalized }

    /// Visible height at the target distance, mm. Used for parallel projection and pan speed.
    public var visibleHeight: Double { 2 * distance * tan(fovY / 2) }

    public var viewMatrix: simd_double4x4 {
        let f = forward, r = right, u = up, p = position
        return simd_double4x4(columns: (
            Vec4(r.x, u.x, -f.x, 0),
            Vec4(r.y, u.y, -f.y, 0),
            Vec4(r.z, u.z, -f.z, 0),
            Vec4(-r.dot(p), -u.dot(p), f.dot(p), 1)
        ))
    }

    public var nearPlane: Double { max(1, distance * 0.001) }
    public var farPlane: Double { distance * 100 }

    public func projectionMatrix(aspect: Double) -> simd_double4x4 {
        let n = nearPlane, f = farPlane
        if isPerspective {
            let y = 1 / tan(fovY / 2)
            let x = y / aspect
            return simd_double4x4(columns: (
                Vec4(x, 0, 0, 0),
                Vec4(0, y, 0, 0),
                Vec4(0, 0, f / (n - f), -1),
                Vec4(0, 0, n * f / (n - f), 0)
            ))
        } else {
            let h = visibleHeight / 2, w = h * aspect
            let near = -f, far = f
            return simd_double4x4(columns: (
                Vec4(1 / w, 0, 0, 0),
                Vec4(0, 1 / h, 0, 0),
                Vec4(0, 0, 1 / (near - far), 0),
                Vec4(0, 0, near / (near - far), 1)
            ))
        }
    }

    public func viewProjection(aspect: Double) -> simd_double4x4 {
        projectionMatrix(aspect: aspect) * viewMatrix
    }

    // MARK: - Navigation

    public mutating func orbit(deltaYaw: Double, deltaPitch: Double) {
        if eyeLevel { lookAround(deltaYaw: deltaYaw, deltaPitch: deltaPitch); return }
        yaw += deltaYaw
        pitch = min(Camera.maxPitch, max(Camera.minPitch, pitch + deltaPitch))
    }

    /// Turns the view about the eye (the eye stays, the target moves).
    public mutating func lookAround(deltaYaw: Double, deltaPitch: Double) {
        let eye = position
        yaw -= deltaYaw     // dragging right turns the view to the right
        pitch = min(Camera.maxPitch, max(Camera.minPitch, pitch + deltaPitch))
        target = eye - eyeDirection * distance
    }

    /// Moves eye and target together along the horizontal view direction (mm).
    public mutating func walk(_ millimetres: Double) {
        var dir = Vec3(forward.x, forward.y, 0)
        if dir.length < 1e-9 { dir = Vec3(sin(yaw), -cos(yaw), 0) * -1 }
        target += dir.normalized * millimetres
    }

    /// Stands the camera at `eye` looking horizontally towards `towards` (or along the
    /// current yaw), a few metres ahead, with a wide-angle lens.
    public mutating func standAt(eye: Vec3, towards: Vec3?) {
        eyeLevel = true
        isPerspective = true
        fovY = 60 * .pi / 180
        distance = 4000
        pitch = 0
        if let t = towards {
            let d = Vec2(t.x - eye.x, t.y - eye.y)
            // forward = (−sin yaw, cos yaw) at pitch 0.
            if d.length > 1 { yaw = atan2(-d.x, d.y) }
        }
        target = eye - eyeDirection * distance
    }

    /// Pans by a screen-space delta in points.
    public mutating func pan(dx: Double, dy: Double, viewportHeight: Double) {
        let mmPerPoint = visibleHeight / max(1, viewportHeight)
        target -= right * (dx * mmPerPoint)
        target += up * (dy * mmPerPoint)
    }

    /// Zooms by a factor (> 1 zooms in). If `anchor` is given, the point under the
    /// cursor stays fixed on screen.
    public mutating func zoom(factor: Double, anchor: Vec3? = nil) {
        let f = max(0.01, factor)
        if let a = anchor {
            target = a + (target - a) / f
        }
        distance = max(10, distance / f)
    }

    public mutating func frame(_ box: BBox, aspect: Double) {
        guard !box.isEmpty else { return }
        target = box.center
        let radius = max(box.diagonal / 2, 100)
        let fit = min(fovY, 2 * atan(tan(fovY / 2) * aspect))
        distance = radius / sin(fit / 2) * 1.1
    }

    // MARK: - Projection

    /// Screen position in points (origin bottom-left) of a world point, nil if behind the eye.
    public func project(_ p: Vec3, viewportSize: Vec2) -> Vec2? {
        let clip = viewProjection(aspect: viewportSize.x / max(1, viewportSize.y)) * Vec4(p.x, p.y, p.z, 1)
        guard clip.w > 1e-9 else { return nil }
        let ndc = Vec2(clip.x, clip.y) / clip.w
        return Vec2((ndc.x + 1) * 0.5 * viewportSize.x, (ndc.y + 1) * 0.5 * viewportSize.y)
    }

    // MARK: - Unprojection

    /// World-space ray through a point given in normalized device coordinates (-1...1).
    public func ray(ndc: Vec2, aspect: Double) -> Ray {
        let invVP = viewProjection(aspect: aspect).inverse
        func unproject(_ z: Double) -> Vec3 {
            let p = invVP * Vec4(ndc.x, ndc.y, z, 1)
            return Vec3(p.x, p.y, p.z) / p.w
        }
        let near = unproject(0), far = unproject(1)
        if isPerspective {
            return Ray(origin: position, direction: far - position)
        }
        return Ray(origin: near, direction: far - near)
    }

    /// Convenience for views: `point` in points with origin bottom-left.
    public func ray(at point: Vec2, viewportSize: Vec2) -> Ray {
        let ndc = Vec2(point.x / viewportSize.x * 2 - 1, point.y / viewportSize.y * 2 - 1)
        return ray(ndc: ndc, aspect: viewportSize.x / max(1, viewportSize.y))
    }
}
