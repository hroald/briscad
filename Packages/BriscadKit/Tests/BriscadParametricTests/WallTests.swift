import BriscadCore
import BriscadGeometry
import BriscadParametric
import Foundation
import Testing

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
        // Box minus the two side faces (8) + two notched faces (6 each) + head and two jambs (6).
        #expect(out.mesh.triangleCount == 8 + 12 + 6)
        // A ray through the door opening passes; one through the wall beside it hits.
        let through = Ray(origin: Vec3(1450, -500, 1000), direction: Vec3(0, 1, 0))
        #expect(out.mesh.intersect(through) == nil)
        let blocked = Ray(origin: Vec3(500, -500, 1000), direction: Vec3(0, 1, 0))
        #expect(out.mesh.intersect(blocked) != nil)
    }

    @Test func windowIsAHole() {
        var spec = WallSpec(points: [Vec2(0, 0), Vec2(3000, 0)], thickness: 100, height: 2400)
        spec.openings = [.window(segment: 0, offset: 1000)]
        let out = WallGenerator.generate(spec)
        #expect(out.mesh.triangleCount == 8 + 16 + 8)
        let through = Ray(origin: Vec3(1600, -500, 1500), direction: Vec3(0, 1, 0))
        #expect(out.mesh.intersect(through) == nil)
        let belowSill = Ray(origin: Vec3(1600, -500, 500), direction: Vec3(0, 1, 0))
        #expect(out.mesh.intersect(belowSill) != nil)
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
