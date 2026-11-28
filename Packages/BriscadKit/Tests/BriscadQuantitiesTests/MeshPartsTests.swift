import BriscadCore
import BriscadGeometry
import BriscadParametric
import BriscadQuantities
import Testing

@Suite struct MeshPartsTests {
    @Test func raggedSlatWallListsEachLengthAndPicksOneSlat() {
        var spec = RailingSpec(path: [Vec2(0, 0), Vec2(2000, 0)], baseZ: 0, height: 2400, infill: .slatWall, location: .stair)
        spec.rake = [Vec2(0, 1000), Vec2(2000, 2200)]
        let mesh = RailingGenerator.generate(spec).mesh
        let slats = mesh.parts.filter { $0.name.hasPrefix("Spile") }
        #expect(slats.count == 20)
        #expect(Set(slats.map { Int($0.length) }).count > 5)           // cut to the rake: many lengths
        #expect(slats.allSatisfy { $0.width == 64 && $0.thickness == 32 && $0.chamfer == 2 })
        // A ray at the middle of slat 1 finds that slat.
        let hit = mesh.intersect(Ray(origin: Vec3(50, -500, 500), direction: Vec3(0, 1, 0)))!
        #expect(mesh.parts[mesh.part(ofTriangle: hit.triangle)!].name == "Spile 1")
        // The cut list groups identical pieces and keeps distinct lengths apart.
        let cut = MeshPartsCutList.parts(of: mesh, source: "test")
        #expect(cut.filter { $0.name == "Spile" }.reduce(0) { $0 + $1.quantity } == 20)
        #expect(cut.contains { $0.name == "Avdekningslist" })
    }

    @Test func partsSurviveAppendAndTransform() {
        var a = TriMesh()
        a.appendPart(TriMesh.box(size: Vec3(10, 10, 10)), name: "A", length: 10, width: 10, thickness: 10)
        var m = TriMesh.box(size: Vec3(1, 1, 1))
        m.append(a.transformed(by: .translation(Vec3(5, 0, 0))), slot: 2)
        #expect(m.parts.count == 1)
        #expect(m.parts[0].firstTriangle == 12)
        #expect(m.part(ofTriangle: 13) == 0 && m.part(ofTriangle: 3) == nil)
    }
}
