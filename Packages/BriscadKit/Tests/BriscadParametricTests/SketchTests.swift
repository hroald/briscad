import BriscadCore
import BriscadGeometry
import BriscadParametric
import Foundation
import Testing

@Suite struct SketchSolverTests {
    @Test func rectangleFromRoughLinesAndLengths() {
        var s = Sketch2D()
        // A rough rectangle drawn by hand, then dimensioned.
        let l1 = s.addLine(from: Vec2(0, 0), to: Vec2(3900, 60))
        let l2 = s.addLine(from: Vec2(3900, 60), to: Vec2(3950, 2900))
        let l3 = s.addLine(from: Vec2(3950, 2900), to: Vec2(40, 2960))
        let l4 = s.addLine(from: Vec2(40, 2960), to: Vec2(0, 0))
        #expect(s.points.count == 4)
        #expect(s.constraints.count == 4)    // auto horizontal/vertical
        s.points[0].fixed = true
        s.setLength(l1, 4000)
        s.setLength(l2, 3000)
        let r = SketchSolver.solve(s)
        #expect(r.converged, "max residual \(r.maxResidual) after \(r.iterations)")
        let out = r.sketch
        #expect(abs(out.lineLength(l1) - 4000) < 0.01)
        #expect(abs(out.lineLength(l2) - 3000) < 0.01)
        #expect(abs(out.lineLength(l3) - 4000) < 0.01)
        #expect(abs(out.lineLength(l4) - 3000) < 0.01)
        #expect(out.points[0].position == .zero)
        let chains = out.chains()
        #expect(chains.count == 1 && chains[0].closed)
    }

    @Test func angleAndParallelConstraints() {
        var s = Sketch2D()
        let base = s.addLine(from: Vec2(0, 0), to: Vec2(1000, 0))
        let diag = s.addLine(from: Vec2(1000, 0), to: Vec2(1500, 400), autoConstrain: false)
        s.points[0].fixed = true
        s.points[1].fixed = true
        s.constraints.append(.angle(base, diag, degrees: 45))
        s.setLength(diag, 1000)
        let r = SketchSolver.solve(s)
        #expect(r.converged)
        let end = r.sketch.position(r.sketch.line(diag)!.b)
        #expect(end.isApproximately(Vec2(1000 + 1000 * cos(Double.pi / 4), 1000 * sin(Double.pi / 4))) || abs(end.x - 1707.1) < 0.5)
    }

    @Test func wallsFollowTheSketch() {
        var s = Sketch2D(wallThickness: 250, wallsAreExterior: true)
        let l1 = s.addLine(from: Vec2(0, 0), to: Vec2(6000, 0))
        s.addLine(from: Vec2(6000, 0), to: Vec2(6000, 4000))
        s.addLine(from: Vec2(6000, 4000), to: Vec2(0, 4000))
        s.addLine(from: Vec2(0, 4000), to: Vec2(0, 0))
        var walls = SketchGenerator.walls(from: s)
        #expect(walls.count == 1 && walls[0].closed && walls[0].sketchLines?.count == 4)
        s.points[0].fixed = true
        s.setLength(l1, 8000)
        let solved = SketchSolver.solve(s).sketch
        walls = SketchGenerator.walls(from: solved)
        #expect(abs(walls[0].segmentLength(0) - 8000) < 0.01)
        #expect(abs(walls[0].segmentLength(2) - 8000) < 0.01)
        #expect(SketchGenerator.mesh(solved).triangleCount > 0)
        // Open chain: an L.
        var t = Sketch2D()
        t.addLine(from: Vec2(0, 0), to: Vec2(3000, 0))
        t.addLine(from: Vec2(3000, 0), to: Vec2(3000, 2000))
        let open = SketchGenerator.walls(from: t)
        #expect(open.count == 1 && !open[0].closed && open[0].points.count == 3)
    }
}
