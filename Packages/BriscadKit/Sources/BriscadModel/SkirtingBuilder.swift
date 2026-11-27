import BriscadCore
import BriscadGeometry
import BriscadParametric
import Foundation

/// Skirting boards around detected rooms, with gaps where doors are.
public enum SkirtingBuilder {
    /// One skirting spec per room on the given floor (world coordinates).
    public static func skirtings(for model: Model, z: Double, height: Double = 58, thickness: Double = 12) -> [(name: String, spec: SkirtingSpec, anchor: Vec3)] {
        let rooms = model.detectRooms().filter { abs($0.z - z) <= 50 }
        // Door openings as world plan segments across the wall.
        var doors: [(Vec2, Vec2, Double)] = []
        for e in model.allEntities {
            guard let w = e.content.wall else { continue }
            let t = model.worldTransform(of: e.id)
            for o in w.openings where o.kind == .door && o.sill < 10 && o.segment < w.segmentCount {
                let (a, b) = w.segment(o.segment)
                let dir = (b - a).normalized
                let p0 = a + dir * o.offset, p1 = a + dir * (o.offset + o.width)
                doors.append((t.apply(toPoint: Vec3(p0.x, p0.y, w.baseZ)).xy, t.apply(toPoint: Vec3(p1.x, p1.y, w.baseZ)).xy, w.thickness))
            }
        }
        var out: [(String, SkirtingSpec, Vec3)] = []
        for room in rooms {
            var ring = room.polygon.outer
            if Polygon2.signedArea(ring) < 0 { ring.reverse() }      // anticlockwise: the room is on the left
            var gaps: [Vec2] = []
            var s0 = 0.0
            for i in 0..<ring.count {
                let a = ring[i], b = ring[(i + 1) % ring.count]
                let len = a.distance(to: b)
                guard len > 1 else { continue }
                let dir = (b - a) / len, n = dir.perpendicular
                for (p0, p1, thick) in doors {
                    // Both door jambs within a wall thickness of this edge and inside its span.
                    func local(_ p: Vec2) -> (Double, Double) { ((p - a).dot(dir), (p - a).dot(n)) }
                    let (u0, v0) = local(p0), (u1, v1) = local(p1)
                    guard abs(v0) <= thick + 30, abs(v1) <= thick + 30 else { continue }
                    let lo = max(0, min(u0, u1)), hi = min(len, max(u0, u1))
                    if hi - lo > 100 { gaps.append(Vec2(s0 + lo, hi - lo)) }
                }
                s0 += len
            }
            let ann = model.settings.annotation(for: room.polygon, z: room.z)
            out.append(("Gulvlister \(ann?.name ?? "rom \(room.id + 1)")", SkirtingSpec(path: ring, closed: true, baseZ: room.z, height: height, thickness: thickness, gaps: gaps),
                        Vec3(room.labelPoint.x, room.labelPoint.y, room.z)))
        }
        return out
    }

    /// Skirting for the one room containing `point` on the floor at `z`.
    public static func skirting(for model: Model, at point: Vec2, z: Double, height: Double = 58, thickness: Double = 12) -> SkirtingSpec? {
        let rooms = model.detectRooms().filter { abs($0.z - z) <= 50 }
        guard let room = rooms.first(where: { $0.polygon.contains(point) }) else { return nil }
        return skirtings(for: model, z: z, height: height, thickness: thickness)
            .first { r in Polygon2(outer: r.spec.path).contains(room.labelPoint) || r.spec.path.count == room.polygon.outer.count && Polygon2(outer: r.spec.path).area - room.polygon.area < 1 }?.spec
    }
}
