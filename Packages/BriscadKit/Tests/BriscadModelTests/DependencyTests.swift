import BriscadCore
import BriscadGeometry
import BriscadModel
import BriscadParametric
import Foundation
import Testing

@Suite @MainActor struct DependencyTests {
    @Test func componentInstancesShareEdits() {
        let doc = Document()
        let a = Entity(name: "Skap A", content: .parametric(.cabinet(CabinetSpec(kind: .base, width: 600))))
        var b = Entity(name: "Skap B", transform: .translation(Vec3(2000, 0, 0)), content: .parametric(.cabinet(CabinetSpec(kind: .base, width: 600))))
        let comp = UUID()
        var a2 = a; a2.links.componentID = comp; b.links.componentID = comp
        doc.perform("Insert") { tx in tx.insert(a2); tx.insert(b) }
        doc.perform("Wider") { tx in tx.setContent(a.id, .parametric(.cabinet(CabinetSpec(kind: .base, width: 800)))) }
        #expect(doc.model[b.id]?.content.cabinet?.width == 800)
        doc.perform("Paint") { tx in tx.setMaterial(b.id, slot: 1, "front-black") }
        #expect(doc.model[a.id]?.materials[1] == "front-black")
        // Positions stay independent.
        #expect(doc.model[b.id]?.transform.apply(toPoint: .zero).x == 2000)
    }

    @Test func hostedObjectsFollowTheirHost() {
        let doc = Document()
        let wall = Entity(name: "Vegg", content: .parametric(.wall(WallSpec(points: [Vec2(0, 0), Vec2(4000, 0)], thickness: 100, height: 2400))))
        var cab = Entity(name: "Skap", transform: .translation(Vec3(1000, 50, 0)), content: .parametric(.cabinet(CabinetSpec(kind: .base))))
        cab.links.host = wall.id
        doc.perform("Insert") { tx in tx.insert(wall); tx.insert(cab) }
        doc.perform("Move wall") { tx in tx.setTransform(wall.id, .translation(Vec3(0, 500, 0))) }
        let p = doc.model[cab.id]!.transform.apply(toPoint: .zero)
        #expect(abs(p.y - 550) < 0.01 && abs(p.x - 1000) < 0.01)
    }

    @Test func roomFinishFollowsTheWalls() {
        let doc = Document()
        let wall = Entity(name: "Vegg", content: .parametric(.wall(WallSpec(points: [Vec2(0, 0), Vec2(4000, 0), Vec2(4000, 3000), Vec2(0, 3000)], closed: true, thickness: 200, height: 2400))))
        doc.perform("Insert") { tx in
            tx.insert(wall)
            tx.modifySettings { $0.rooms = [RoomAnnotation(anchor: Vec2(2000, 1500), name: "Rom")] }
        }
        doc.perform("Floor") { tx in FloorFinish.apply(MaterialLibrary.material("oak-floor")!, roomNamed: "Rom", into: &tx) }
        let finish = doc.model.allEntities.first { $0.content.slab?.construction == .finish }!
        let before = finish.content.slab!.area
        // Widen the room by moving the east wall out 1 m.
        doc.perform("Wider") { tx in
            tx.setContent(wall.id, .parametric(.wall(WallSpec(points: [Vec2(0, 0), Vec2(5000, 0), Vec2(5000, 3000), Vec2(0, 3000)], closed: true, thickness: 200, height: 2400))))
        }
        let after = doc.model[finish.id]!.content.slab!.area
        #expect(after - before > 2_000_000)      // ≈ 1 m × 2.8 m more floor
    }
}

@Suite @MainActor struct StairGuardTests {
    @Test func closedOuterWallsDoNotHideBalusters() {
        var b = TransactionBuilder.standalone(Model())
        b.insert(Entity(name: "Yttervegg", content: .parametric(.wall(WallSpec(points: [Vec2(0, 0), Vec2(8000, 0), Vec2(8000, 6000), Vec2(0, 6000)],
                                                                             closed: true, thickness: 250, height: 2400)))))
        // A straight stair in the middle of the house, open on its left, along a wall on its right.
        let stair = Entity(name: "Trapp", content: .parametric(.stair(StairSpec(kind: .straight, origin: Vec2(3000, 2000), direction: .pi / 2,
                                                                                     handrailLeft: true, handrailRight: true, balusters: true))))
        b.insert(stair)
        b.insert(Entity(name: "Vegg", content: .parametric(.wall(WallSpec(points: [Vec2(2950, 2000), Vec2(2950, 5000)], thickness: 100, height: 2400)))))
        StairGuards.update(&b)
        let spec = b.model[stair.id]!.content.stair!
        let out = StairGenerator.generate(spec)
        var open = spec; open.guards = []
        let all = StairGenerator.generate(open).balusterCount
        #expect(out.balusterCount > 0)                 // the open side keeps them
        #expect(out.balusterCount < all)                // the side along the inner wall loses them
    }
}
