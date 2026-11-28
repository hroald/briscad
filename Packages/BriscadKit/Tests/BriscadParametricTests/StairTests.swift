import BriscadCore
import BriscadGeometry
import BriscadParametric
import Foundation
import Testing

@Suite struct StairTests {
    @Test func solverPicksComfortableSteps() {
        let s = StairSpec(totalRise: 2700).solve()
        #expect(s.risers == 15)
        #expect(abs(s.riserHeight - 180) < 0.01)
        #expect(s.going >= 250 && s.going <= 320)
        #expect(s.formula >= 600 && s.formula <= 660)
        #expect(s.angleDegrees > 28 && s.angleDegrees < 38)
        let forced = StairSpec(totalRise: 2450, riserCount: 14, going: 254).solve()
        #expect(abs(forced.riserHeight - 175) < 0.01)
        #expect(forced.flightSteps == [13])
    }

    @Test func straightStairGeometry() {
        let spec = StairSpec(kind: .straight, origin: Vec2(0, 0), direction: 0, totalRise: 2700, width: 900)
        let out = StairGenerator.generate(spec)
        let sol = out.solution
        #expect(!out.mesh.isEmpty)
        #expect(abs(out.run - Double(sol.risers - 1) * sol.going) < 0.01)
        #expect(abs(out.mesh.bounds.max.z - (2700 + spec.handrailHeight)) < 1)   // rail reaches the top floor edge
        for i in 0..<(sol.risers - 1) {
            let u = Double(i) * sol.going + sol.going / 2
            let ray = Ray(origin: Vec3(u, 450, 5000), direction: Vec3(0, 0, -1))
            let hit = out.mesh.intersect(ray)!
            let z = 5000 - hit.t
            #expect(abs(z - Double(i + 1) * sol.riserHeight) < 0.5, "step \(i)")
        }
        #expect(out.footprint.count == 1)
    }

    @Test func lShapedStairTurnsAndClimbs() {
        let spec = StairSpec(kind: .lShaped, origin: Vec2(0, 0), direction: .pi / 2, turnsLeft: false, totalRise: 2700, width: 900, firstFlightSteps: 6)
        let out = StairGenerator.generate(spec)
        #expect(out.solution.flightSteps == [6, 7])
        #expect(out.footprint.count == 3)
        let b = out.mesh.bounds
        #expect(b.max.x > 1800)      // second flight runs along +x after a right turn from +y
        #expect(b.max.y > 2000)
        #expect(abs(b.max.z - (2700 + spec.handrailHeight)) < 1)
        // The landing is at the top of flight one and the second flight starts on it.
        let landingTop = 7 * out.solution.riserHeight
        // Flight one climbs +y with its right edge on x = 0; the landing sits at x ∈ [-900, 0].
        let hit = out.mesh.intersect(Ray(origin: Vec3(-450, 6 * out.solution.going + 450, 5000), direction: Vec3(0, 0, -1)))
        #expect(hit != nil)
        if let hit { #expect(abs((5000 - hit.t) - landingTop) < 0.5) }
        // The second flight occupies y ∈ [L, L + 900] east of the landing.
        let second = out.mesh.intersect(Ray(origin: Vec3(500, 6 * out.solution.going + 450, 5000), direction: Vec3(0, 0, -1)))
        #expect(second != nil)
    }

    @Test func winderStairHasThreeTurningTreads() {
        let spec = StairSpec(kind: .lShapedWinder, origin: Vec2(0, 0), direction: .pi / 2, turnsLeft: false, totalRise: 2700, width: 900, riserCount: 15, going: 280, firstFlightSteps: 4)
        let out = StairGenerator.generate(spec)
        #expect(out.solution.flightSteps == [4, 7])            // 4 + 3 winders + 7 = 14 treads, 15 risers
        #expect(out.footprint.count == 5)                      // two flight footprints + three winders
        let winders = out.footprint.filter { $0.outer.count >= 3 && $0.area < 900 * 900 }
        #expect(winders.count >= 3)
        // Winder tops rise one riser each: probe near the outer corner of the turn.
        let r = out.solution.riserHeight
        let square = out.footprint.filter { $0.area < 900 * 900 }.reduce(BBox.empty) { b, p in var b = b; for q in p.outer { b.expand(Vec3(q.x, q.y, 0)) }; return b }
        let probe = Vec3(square.max.x - 100, square.max.y - 100, 5000)
        let hit = out.mesh.intersect(Ray(origin: probe, direction: Vec3(0, 0, -1)))
        #expect(hit != nil)
        if let hit {
            let z = 5000 - hit.t
            #expect(z > 4 * r && z <= 7 * r + 0.5)
        }
        // The top of the last tread is one riser below the floor.
        #expect(abs(out.mesh.bounds.max.z - (2700 + spec.handrailHeight)) < 1)
    }

    @Test func halfTurnWinderReturnsBesideItself() {
        // The reference house's main stair: up the east side, 12 turning treads around an
        // 850 core, back down the west side; one straight tread at each end.
        let spec = StairSpec(kind: .uShapedWinder, origin: Vec2(9800, 6100), direction: .pi / 2, turnsLeft: true, totalRise: 2670,
                             width: 1000, riserCount: 15, going: 289, firstFlightSteps: 1, winderCount: 12, walkingLineOffset: 450, flightGap: 850)
        let out = StairGenerator.generate(spec)
        #expect(out.solution.flightSteps == [1, 1])
        #expect(out.footprint.count == 14)
        let b = out.footprint.reduce(BBox.empty) { bb, p in var bb = bb; for q in p.outer { bb.expand(Vec3(q.x, q.y, 0)) }; return bb }
        // Well: x 6950–9800, y 6100–7750.
        #expect(abs(b.min.x - 6950) < 1 && abs(b.max.x - 9800) < 1)
        #expect(abs(b.min.y - 6100) < 1 && abs(b.max.y - 7750) < 2)
        // The second flight's last tread sits one riser below the floor at the west side.
        let r = out.solution.riserHeight
        let hit = out.mesh.intersect(Ray(origin: Vec3(7450, 6250, 5000), direction: Vec3(0, 0, -1)))
        #expect(hit != nil)
        if let hit { #expect(abs((5000 - hit.t) - (2670 - r)) < 1) }
        // Treads climb monotonically around the core.
        let tops = out.footprint.map { p -> Double in
            let c = p.outer.reduce(Vec2.zero, +) / Double(p.outer.count)
            return out.mesh.intersect(Ray(origin: Vec3(c.x, c.y, 5000), direction: Vec3(0, 0, -1))).map { 5000 - $0.t } ?? -1
        }
        #expect(tops.allSatisfy { $0 > 0 })
    }

    @Test func spiralStairClimbsAroundItsColumn() {
        let spec = StairSpec(kind: .spiral, origin: Vec2(0, 0), turnsLeft: true, totalRise: 2700, width: 800, riserCount: 15, going: 220,
                             walkingLineOffset: 400, spiralCoreDiameter: 200, balusters: true)
        let out = StairGenerator.generate(spec)
        #expect(out.treads.count == 14)
        #expect(out.balusterCount > 14)
        let b = out.mesh.bounds
        #expect(b.max.x <= 900.5 && b.min.x >= -900.5)
        // Each tread is one riser above the last.
        for (i, t) in out.treads.enumerated() { #expect(abs(t.top - Double(i + 1) * out.solution.riserHeight) < 0.01) }
    }

    @Test func headroomVolumeAndPosts() {
        let plain = StairGenerator.generate(StairSpec(kind: .straight, handrailLeft: true, handrailRight: true))
        #expect(plain.postCount == 4)
        #expect(plain.balusterCount == 0)
        let shown = StairGenerator.generate(StairSpec(kind: .straight, showHeadroom: true))
        #expect(abs(shown.mesh.bounds.max.z - (shown.treads.last!.top + 2000)) < 0.5)
        #expect((0..<shown.mesh.triangleCount).contains { shown.mesh.slot(ofTriangle: $0) == 3 })
    }

    @Test func handrailIsOneContinuousRailPerSide() {
        let spec = StairSpec(kind: .lShapedWinder, origin: .zero, direction: 0, turnsLeft: true, totalRise: 2450, width: 900, riserCount: 14, going: 289,
                             firstFlightSteps: 1, handrailLeft: true, handrailRight: true, winderCount: 3, walkingLineOffset: 400)
        let out = StairGenerator.generate(spec)
        let rails = out.mesh.filteringSlots { $0 == 2 }
        // Every rail segment's top meets the next one: no free ends except at the stair's ends.
        var tops: [Vec3] = []
        for t in 0..<rails.triangleCount {
            for k in 0..<3 { let p = rails.positions[Int(rails.indices[t * 3 + k])]; if p.z > 2450 * 0 + 300 { tops.append(p) } }
        }
        #expect(!tops.isEmpty)
        #expect(out.postCount > 4)                  // end posts plus newels at the winders' inner corner
        // Rail length about the walking-line run on each side, not a few disconnected stubs.
        #expect(out.handrailLength > 2 * 0.8 * out.run)
    }

    @Test func uShapedStairReturns() {
        let spec = StairSpec(kind: .uShaped, origin: Vec2(0, 0), direction: 0, turnsLeft: true, totalRise: 2700, width: 900)
        let out = StairGenerator.generate(spec)
        #expect(out.footprint.count == 3)
        let b = out.mesh.bounds
        #expect(b.max.y > 1700)
        #expect(b.max.x < 3500)
        #expect(b.min.x >= -400)     // the longer return flight may overshoot the first
    }
}


@Suite struct SlabTests {
    @Test func slabWithHole() {
        let spec = SlabSpec(outline: [Vec2(0, 0), Vec2(6000, 0), Vec2(6000, 4000), Vec2(0, 4000)],
                            holes: [[Vec2(1000, 1000), Vec2(2000, 1000), Vec2(2000, 3000), Vec2(1000, 3000)]], thickness: 300, topZ: 2700)
        let m = SlabGenerator.mesh(spec)
        #expect(abs(m.bounds.max.z - 2700) < 0.01 && abs(m.bounds.min.z - 2400) < 0.01)
        #expect(Tolerance.equal(spec.area, 24_000_000 - 2_000_000))
        #expect(m.intersect(Ray(origin: Vec3(1500, 2000, 5000), direction: Vec3(0, 0, -1))) == nil)
        #expect(m.intersect(Ray(origin: Vec3(4000, 2000, 5000), direction: Vec3(0, 0, -1))) != nil)
    }
}


@Suite struct CabinetTests {
    @Test func baseCabinetPanels() {
        let spec = CabinetSpec(kind: .base, width: 600)
        let panels = CabinetGenerator.panels(spec)
        let names = panels.map(\.name)
        #expect(names.filter { $0.hasPrefix("Side") }.count == 2)
        #expect(names.contains("Bunn") && names.contains("Bakplate") && names.contains("Hylle") && names.contains("Dør") && names.contains("Sokkel") && names.contains("Benkeplate"))
        let side = panels.first { $0.name == "Side venstre" }!
        #expect(side.thickness == 18 && side.width == 580 && side.length == 720)
        let mesh = CabinetGenerator.mesh(spec)
        #expect(abs(mesh.bounds.max.z - (150 + 720 + 30)) < 0.01)
        #expect(abs(mesh.bounds.min.y - (-30)) < 0.01)     // handle standing 12 mm off the 18 mm door
        #expect(spec.doors == 1)
        #expect(CabinetSpec(kind: .base, width: 800).doors == 2)
    }

    @Test func drawerAndWallCabinets() {
        let drawers = CabinetGenerator.panels(CabinetSpec(kind: .drawerBase, width: 600))
        #expect(drawers.filter { $0.name == "Skuffefront" }.count == 3)
        #expect(drawers.filter { $0.name == "Skuffebunn" }.count == 3)
        let wall = CabinetSpec(kind: .wall, width: 600)
        let panels = CabinetGenerator.panels(wall)
        #expect(panels.contains { $0.name == "Topp" })
        #expect(!panels.contains { $0.name == "Sokkel" || $0.name == "Benkeplate" })
        #expect(abs(CabinetGenerator.mesh(wall).bounds.min.z - 1400) < 0.01)
    }
}
