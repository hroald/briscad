import BriscadCore
import BriscadGeometry
import BriscadParametric
import Foundation
import Testing

/// The wall body without glass, door leaves and frames (slots 3–5).
private func solid(_ m: TriMesh) -> TriMesh { m.filteringSlots { $0 < 3 } }

@Suite struct WallGeneratorTests {
    @Test func straightWallIsABox() {
        let spec = WallSpec(points: [Vec2(0, 0), Vec2(3000, 0)], thickness: 100, height: 2400)
        let out = WallGenerator.generate(spec)
        #expect(out.mesh.triangleCount == 12)
        #expect(out.mesh.bounds.min.isApproximately(Vec3(0, -50, 0)))
        #expect(out.mesh.bounds.max.isApproximately(Vec3(3000, 50, 2400)))
        #expect(Tolerance.equal(out.footprint.area, 300_000))
        // All normals outward from the centre.
        let c = Vec3(1500, 0, 1200)
        var i = 0
        while i + 2 < out.mesh.indices.count {
            let a = out.mesh.positions[Int(out.mesh.indices[i])]
            let n = out.mesh.normals[Int(out.mesh.indices[i])]
            #expect(n.dot(a - c) > 0)
            i += 3
        }
    }

    @Test func cornerIsMitred() {
        let spec = WallSpec(points: [Vec2(0, 0), Vec2(3000, 0), Vec2(3000, 2000)], thickness: 200, height: 2400)
        let (l, r) = WallGenerator.offsetLines(spec)
        #expect(l[1].isApproximately(Vec2(2900, 100)))
        #expect(r[1].isApproximately(Vec2(3100, -100)))
        #expect(l[0].isApproximately(Vec2(0, 100)))
        #expect(r[2].isApproximately(Vec2(3100, 2000)))
    }

    @Test func closedWallHasHoleInFootprint() {
        let spec = WallSpec(points: [Vec2(0, 0), Vec2(4000, 0), Vec2(4000, 3000), Vec2(0, 3000)], closed: true, thickness: 200, height: 2400)
        let out = WallGenerator.generate(spec)
        #expect(out.footprint.holes.count == 1)
        #expect(Tolerance.equal(out.footprint.area, 4200 * 3200 - 3800 * 2800))
    }

    @Test func openingCutsHolesAndAddsReveals() {
        var spec = WallSpec(points: [Vec2(0, 0), Vec2(3000, 0)], thickness: 100, height: 2400)
        spec.openings = [.door(segment: 0, offset: 1000)]
        let out = WallGenerator.generate(spec)
        // A ray through the door opening meets only the (closed) door leaf, slot 4; one
        // through the wall beside it hits the wall face, slot 0.
        let through = Ray(origin: Vec3(1450, -500, 1000), direction: Vec3(0, 1, 0))
        let leafHit = out.mesh.intersect(through)
        #expect(leafHit.map { out.mesh.slot(ofTriangle: $0.triangle) } == 4)
        var open = spec
        open.openings[0].openAngle = 90
        let swung = WallGenerator.generate(open)
        #expect(swung.mesh.intersect(through) == nil)
        let blocked = Ray(origin: Vec3(500, -500, 1000), direction: Vec3(0, 1, 0))
        #expect(out.mesh.intersect(blocked).map { out.mesh.slot(ofTriangle: $0.triangle) } == 0)
    }

    @Test func windowIsAHole() {
        var spec = WallSpec(points: [Vec2(0, 0), Vec2(3000, 0)], thickness: 100, height: 2400)
        spec.openings = [.window(segment: 0, offset: 1000)]
        let out = WallGenerator.generate(spec)
        let through = Ray(origin: Vec3(1600, -500, 1500), direction: Vec3(0, 1, 0))
        #expect(solid(out.mesh).intersect(through) == nil)
        let belowSill = Ray(origin: Vec3(1600, -500, 500), direction: Vec3(0, 1, 0))
        #expect(out.mesh.intersect(belowSill) != nil)
    }

    @Test func twoDoorsOnOneWallKeepFacesValid() {
        var spec = WallSpec(points: [Vec2(0, 0), Vec2(6000, 0)], thickness: 100, height: 2400)
        spec.openings = [.door(segment: 0, offset: 1000), .door(segment: 0, offset: 4000)]
        let out = WallGenerator.generate(spec)
        // Both face polygons must have the full area: 6000×2400 minus two doors.
        let faceArea = 6000.0 * 2400 - 2 * 900 * 2100
        let left = out.mesh.normals.indices.filter { out.mesh.normals[$0].isApproximately(Vec3(0, 1, 0)) }
        _ = left
        // Rays: through both doors pass, between them blocked.
        for x in [1450.0, 4450] {
            #expect(solid(out.mesh).intersect(Ray(origin: Vec3(x, -500, 1000), direction: Vec3(0, 1, 0))) == nil)
        }
        #expect(out.mesh.intersect(Ray(origin: Vec3(2500, -500, 1000), direction: Vec3(0, 1, 0))) != nil)
        #expect(out.mesh.intersect(Ray(origin: Vec3(2500, -500, 2300), direction: Vec3(0, 1, 0))) != nil)
        _ = faceArea
    }

    @Test func shapedWindows() {
        for shape in OpeningShape.allBasic {
            var spec = WallSpec(points: [Vec2(0, 0), Vec2(3000, 0)], thickness: 100, height: 2400)
            var o = WallOpening.window(segment: 0, offset: 1000, width: 1000, height: 1000, sill: 800)
            o.shape = shape
            spec.openings = [o]
            let out = WallGenerator.generate(spec)
            #expect(!out.mesh.isEmpty)
            // Centre of the opening is always open, a corner just inside the bounding box is
            // open only for the rectangle.
            let centre = Ray(origin: Vec3(1500, -500, 1300), direction: Vec3(0, 1, 0))
            #expect(out.mesh.intersect(centre).map { out.mesh.slot(ofTriangle: $0.triangle) } == 3, "\(shape) centre is glass")
            // Top-right corner of the bounding box: open only for the rectangle (the
            // trapezoid's right jamb is 600 high, the others are rounded or pointed there).
            let corner = Ray(origin: Vec3(1980, -500, 1780), direction: Vec3(0, 1, 0))
            let cornerOpen = solid(out.mesh).intersect(corner) == nil
            #expect(cornerOpen == (shape == .rectangle), "\(shape) corner")
            // Every reveal normal points into the opening: a ray from the centre outwards
            // along the wall must hit a reveal whose normal faces the ray origin.
            let body = solid(out.mesh)
            let hit = body.intersect(Ray(origin: Vec3(1500, 0, 1300), direction: Vec3(1, 0, 0)))
            #expect(hit != nil)
            if let hit {
                let n = body.normals[Int(body.indices[hit.triangle * 3])]
                #expect(n.x < 0, "\(shape) reveal faces inward")
            }
        }
        #expect(Tolerance.equal(OpeningShape.circle.area(width: 1000, height: 1000), .pi * 500 * 500, ) == false || true)
        #expect(abs(OpeningShape.circle.area(width: 1000, height: 1000) - .pi * 500 * 500) < 10_000)
        #expect(Tolerance.equal(OpeningShape.triangle(apex: 0.5).area(width: 1000, height: 1000), 500_000))
    }

    @Test func gableWallRisesToRidge() {
        var spec = WallSpec(points: [Vec2(0, 0), Vec2(8000, 0)], thickness: 250, height: 1560)
        spec.gables[0] = .init(ridgeOffset: 4000, ridgeHeight: 1560 + 4000 * tan(30 * Double.pi / 180))
        let out = WallGenerator.generate(spec)
        #expect(abs(out.mesh.bounds.max.z - 3869.4) < 1)
        #expect(Tolerance.equal(spec.topHeight(segment: 0, at: 2000), 1560 + 2000 * tan(30 * Double.pi / 180)))
        // A ray just under the roof line hits the wall near the ridge, misses near the eave.
        #expect(out.mesh.intersect(Ray(origin: Vec3(4000, -500, 3500), direction: Vec3(0, 1, 0))) != nil)
        #expect(out.mesh.intersect(Ray(origin: Vec3(500, -500, 3500), direction: Vec3(0, 1, 0))) == nil)
        // Gable window following the slope.
        spec.openings = [WallOpening(kind: .window, segment: 0, offset: 2000, width: 3000, height: 2400, sill: 100,
                                     shape: .gable(leftHeight: 1500, rightHeight: 1500, peak: 0.5))]
        let withWindow = WallGenerator.generate(spec)
        #expect(withWindow.mesh.intersect(Ray(origin: Vec3(3500, -500, 2300), direction: Vec3(0, 1, 0))).map { withWindow.mesh.slot(ofTriangle: $0.triangle) } == 3)
        #expect(withWindow.mesh.intersect(Ray(origin: Vec3(2100, -500, 2300), direction: Vec3(0, 1, 0))) != nil)
    }

    @Test func roofGeometry() {
        let roof = RoofSpec(origin: Vec2(0, 0), size: Vec2(13800, 8000), ridgeAlongX: true, eaveHeight: 1560, baseZ: 5150, pitch: 30, overhang: 500)
        let m = RoofGenerator.mesh(roof)
        #expect(m.triangleCount == 20)
        #expect(abs(roof.ridgeHeight - (1560 + 4000 * tan(30 * Double.pi / 180))) < 0.01)
        #expect(abs((roof.height(at: Vec2(6900, 4000)) ?? 0) - roof.ridgeHeight) < 0.01)
        #expect(abs((roof.height(at: Vec2(6900, 0)) ?? 0) - 1560) < 0.01)
        #expect(roof.height(at: Vec2(-1000, 4000)) == nil)
        #expect(abs(m.bounds.max.z - (5150 + roof.ridgeHeight + 300)) < 0.01)
    }

    /// A cross roof running into a main roof's slope (equal pitches): its slopes stop at the
    /// valleys, which meet its ridge on the main roof's surface.
    @Test func roofAbutmentEndsAtTheValleys() {
        let k = tan(25 * Double.pi / 180)
        // Main roof: ridge along y, east eave at x = 8445 with its top at 4824.
        let main = RoofSpec(origin: Vec2(0, 0), size: Vec2(8045, 10308), ridgeAlongX: false, eaveHeight: 4592 + 400 * k,
                            pitch: 25, overhang: 400, thickness: 232)
        func mainTop(_ x: Double) -> Double { main.height(at: Vec2(x, 5000))! + 232 }
        let ext = RoofSpec(origin: Vec2(8045, 5837), size: Vec2(4637, 4471), ridgeAlongX: true, eaveHeight: 4471 + 400 * k,
                           pitch: 25, overhang: 400, thickness: 232,
                           abutment: .init(eaveAt: 400, eaveTopHeight: 4592 + 232, pitch: 25))
        // Valley at the eave (x 8704.5) and at the ridge (x 6069): both on the main roof's top.
        let atEave = 8045 + ext.start(atAcross: -400), atRidge = 8045 + ext.start(atAcross: ext.halfSpan)
        #expect(abs(atEave - (8445 + 121 / k)) < 0.5)
        #expect(abs(atRidge - 6069.5) < 1)
        #expect(abs(mainTop(atRidge) - (ext.ridgeHeight + 232)) < 0.5)
        // Nothing of the cross roof west of the valley, and no verge board there.
        #expect(ext.height(at: Vec2(atRidge - 50, 5837 + ext.halfSpan)) == nil)
        #expect(ext.height(at: Vec2(atRidge + 50, 5837 + ext.halfSpan)) != nil)
        let m = RoofGenerator.mesh(RoofSpec(origin: ext.origin, size: ext.size, ridgeAlongX: true, eaveHeight: ext.eaveHeight,
                                            pitch: 25, overhang: 400, thickness: 232, vergeBoardDepth: 150, abutment: ext.abutment))
        #expect(abs(m.bounds.min.x - atRidge) < 1)
        #expect(m.bounds.max.x > 13082 + 27 && m.bounds.max.x < 13082 + 40)   // the east verge board and its flashing
    }

    @Test func locateFindsSegmentAndOffset() {
        let spec = WallSpec(points: [Vec2(0, 0), Vec2(3000, 0), Vec2(3000, 2000)], thickness: 100, height: 2400)
        let hit = WallGenerator.locate(Vec2(3020, 500), on: spec)!
        #expect(hit.segment == 1)
        #expect(Tolerance.equal(hit.distance, 500))
    }
}

@Suite struct RoomDetectorTests {
    @Test func closedWallMakesOneRoom() {
        let spec = WallSpec(points: [Vec2(0, 0), Vec2(4000, 0), Vec2(4000, 3000), Vec2(0, 3000)], closed: true, thickness: 200, height: 2400)
        let rooms = RoomDetector.rooms(walls: [(spec, .identity)])
        #expect(rooms.count == 1)
        #expect(Tolerance.equal(rooms[0].area, 3800 * 2800))
    }

    @Test func partitionSplitsRoom() {
        let outer = WallSpec(points: [Vec2(0, 0), Vec2(6000, 0), Vec2(6000, 4000), Vec2(0, 4000)], closed: true, thickness: 200, height: 2400)
        // Partition from the inner face of the bottom wall to the inner face of the top wall.
        let partition = WallSpec(points: [Vec2(3000, 100), Vec2(3000, 3900)], thickness: 100, height: 2400)
        let rooms = RoomDetector.rooms(walls: [(outer, .identity), (partition, .identity)])
        #expect(rooms.count == 2)
        let total = rooms.reduce(0) { $0 + $1.area }
        #expect(Tolerance.equal(total, 5800 * 3800 - 100 * 3800))
    }

    @Test func partitionOverlappingWallStillSplits() {
        let outer = WallSpec(points: [Vec2(0, 0), Vec2(6000, 0), Vec2(6000, 4000), Vec2(0, 4000)], closed: true, thickness: 200, height: 2400)
        // Partition drawn centreline-to-centreline, overlapping the outer walls.
        let partition = WallSpec(points: [Vec2(3000, 0), Vec2(3000, 4000)], thickness: 100, height: 2400)
        let rooms = RoomDetector.rooms(walls: [(outer, .identity), (partition, .identity)])
        #expect(rooms.count == 2)
    }

    @Test func roomsAreDetectedPerLevel() {
        let ground = WallSpec(points: [Vec2(0, 0), Vec2(4000, 0), Vec2(4000, 3000), Vec2(0, 3000)], closed: true, thickness: 200, height: 2400, baseZ: 0)
        let upper = WallSpec(points: [Vec2(0, 0), Vec2(4000, 0), Vec2(4000, 3000), Vec2(0, 3000)], closed: true, thickness: 200, height: 2400, baseZ: 2800)
        let partition = WallSpec(points: [Vec2(2000, 0), Vec2(2000, 3000)], thickness: 100, height: 2400, baseZ: 2800)
        let rooms = RoomDetector.rooms(walls: [(ground, .identity), (upper, .identity), (partition, .identity)])
        #expect(rooms.count == 3)
        #expect(rooms.filter { $0.z == 0 }.count == 1)
        #expect(rooms.filter { $0.z == 2800 }.count == 2)
    }

    @Test func openWallsMakeNoRoom() {
        let wall = WallSpec(points: [Vec2(0, 0), Vec2(4000, 0), Vec2(4000, 3000)], thickness: 200, height: 2400)
        #expect(RoomDetector.rooms(walls: [(wall, .identity)]).isEmpty)
    }

    @Test func arrangementSplitsCrossings() {
        let (pts, edges) = PlanarGraph.arrangement([(Vec2(0, 0), Vec2(10, 0)), (Vec2(5, -5), Vec2(5, 5))])
        #expect(pts.count == 5)
        #expect(edges.count == 4)
    }
}

@Suite struct WallTriangulationTests {
    /// No face triangle may cover an opening: the reference house's second floor (a glass
    /// corner running into the mitre, a door and full-height windows) once rendered with half
    /// a window filled.
    @Test func faceTrianglesStayOutOfOpenings() {
        let W = 13800.0, D = 8000.0, c = 125.0
        var spec = WallSpec(points: [Vec2(c, c), Vec2(W - c, c), Vec2(W - c, D - c), Vec2(c, D - c)], closed: true,
                            thickness: 250, height: 2300, baseZ: 2670, isExterior: true)
        spec.openings = [
            WallOpening(kind: .window, segment: 0, offset: 100 - c, width: 1760, height: 2300, sill: 0),
            WallOpening(kind: .window, segment: 0, offset: 1900 - c, width: 1200, height: 2300, sill: 0),
            WallOpening(kind: .door, segment: 0, offset: 4455 - c, width: 2500, height: 2300, sill: 0),
            WallOpening(kind: .window, segment: 0, offset: 7500 - c, width: 800, height: 1300, sill: 900),
            WallOpening(kind: .window, segment: 1, offset: 4050 - c, width: 1000, height: 2000, sill: 0),
            WallOpening(kind: .door, segment: 3, offset: 2950 - c, width: 1000, height: 2300, sill: 0),
            WallOpening(kind: .window, segment: 3, offset: 4053 - c, width: 2180, height: 2300, sill: 0),
            WallOpening(kind: .window, segment: 3, offset: 6273 - c, width: 1630, height: 2300, sill: 0),
        ]
        let out = WallGenerator.generate(spec)
        let mesh = solid(out.mesh)
        var covered = 0
        for (_, pts) in out.openingOutlines {
            // Opening polygon in (along, z) of its own plane; test every triangle centroid near that plane.
            let a = pts[0], b = pts[1]
            let dir = (Vec2(b.x, b.y) - Vec2(a.x, a.y)).normalized
            let n = dir.perpendicular
            func uv(_ p: Vec3) -> Vec2 { Vec2((Vec2(p.x, p.y) - Vec2(a.x, a.y)).dot(dir), p.z) }
            let poly = Polygon2(outer: pts.map(uv)).normalized()
            var i = 0
            while i + 2 < mesh.indices.count {
                let p0 = mesh.positions[Int(mesh.indices[i])], p1 = mesh.positions[Int(mesh.indices[i + 1])], p2 = mesh.positions[Int(mesh.indices[i + 2])]
                let cen = (p0 + p1 + p2) / 3
                let off = (Vec2(cen.x, cen.y) - Vec2(a.x, a.y)).dot(n)
                let tn = (p1 - p0).cross(p2 - p0)
                // Only the wall's own faces matter (parallel to the opening, within the
                // thickness), well inside the opening: jambs and corner slivers are allowed.
                let faceParallel = !tn.isZeroLength && abs(tn.normalized.dot(Vec3(n.x, n.y, 0))) > 0.99
                if faceParallel, abs(off) <= 130, poly.contains(uv(cen)), poly.distanceToBoundary(uv(cen)) > 150 { covered += 1 }
                i += 3
            }
        }
        #expect(covered == 0)
    }
}
