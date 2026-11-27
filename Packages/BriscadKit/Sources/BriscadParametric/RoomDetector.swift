import BriscadCore
import BriscadGeometry
import Foundation

/// A floor region enclosed by walls.
public struct DetectedRoom: Sendable, Equatable, Identifiable {
    public var id: Int
    /// World XY polygon of the net floor area (inside wall faces).
    public var polygon: Polygon2
    /// Net floor area, mm².
    public var area: Double
    /// A point inside the room, for labels.
    public var labelPoint: Vec2
    public var perimeter: Double

    public var areaSquareMetres: Double { area / 1_000_000 }
}

public enum RoomDetector {
    /// Finds rooms from walls given in world space. Regions smaller than `minimumArea`
    /// (mm², default 0.3 m²) are ignored.
    public static func rooms(walls: [(spec: WallSpec, transform: Transform)], minimumArea: Double = 300_000) -> [DetectedRoom] {
        var segments: [(Vec2, Vec2)] = []
        var footprints: [Polygon2] = []
        for (spec, t) in walls {
            let out = WallGenerator.generate(spec)
            func w(_ p: Vec2) -> Vec2 { t.apply(toPoint: Vec3(p.x, p.y, spec.baseZ)).xy }
            segments += out.faceSegments.map { (w($0.0), w($0.1)) }
            footprints.append(Polygon2(outer: out.footprint.outer.map(w), holes: out.footprint.holes.map { $0.map(w) }).normalized())
        }
        guard !segments.isEmpty else { return [] }
        let (points, edges) = PlanarGraph.arrangement(segments)
        let faces = PlanarGraph.polygonize(points: points, edges: edges)
        var rooms: [DetectedRoom] = []
        for face in faces {
            let poly = Polygon2(outer: face.outer.map { points[$0] }, holes: face.holes.map { $0.map { points[$0] } }).normalized()
            guard poly.area >= minimumArea else { continue }
            guard let inside = interiorPoint(poly) else { continue }
            if footprints.contains(where: { $0.contains(inside) }) { continue }
            rooms.append(DetectedRoom(id: rooms.count, polygon: poly, area: poly.area, labelPoint: inside, perimeter: poly.perimeter))
        }
        rooms.sort { $0.area > $1.area }
        for i in rooms.indices { rooms[i].id = i }
        return rooms
    }

    /// Centroid of the largest triangle of the polygon's triangulation: always inside.
    static func interiorPoint(_ poly: Polygon2) -> Vec2? {
        let (v, tris) = poly.triangulate()
        var best: (Double, Vec2)? = nil
        for (a, b, c) in tris {
            let area = abs((v[b] - v[a]).cross(v[c] - v[a]))
            if best == nil || area > best!.0 { best = (area, (v[a] + v[b] + v[c]) / 3) }
        }
        return best?.1
    }
}
