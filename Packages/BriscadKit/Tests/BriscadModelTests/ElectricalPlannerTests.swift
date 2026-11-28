import BriscadCore
import BriscadGeometry
import BriscadModel
import BriscadParametric
import Testing

@Suite struct ElectricalPlannerTests {
    @Test func routesFeedChainAndSwitchLeg() {
        var b = TransactionBuilder.standalone(Model())
        let a = Entity(name: "L1", transform: .translation(Vec3(1000, 1000, 2400)), content: .parametric(.light(LightSpec(kind: .downlight))))
        let c = Entity(name: "L2", transform: .translation(Vec3(3000, 1000, 2400)), content: .parametric(.light(LightSpec(kind: .downlight))))
        b.insert(a); b.insert(c)
        let circuit = ElectricalPlanner.Circuit(name: "Kurs 1", riser: [Vec3(0, 0, 1800), Vec3(0, 0, 2450)], groups: [
            .init(name: "Rom", lights: [a.id, c.id], switchAt: Vec3(500, 50, 1050), switchFacing: Vec2(0, 1), zone: { _ in 2450 }),
        ])
        let lengths = ElectricalPlanner.build([circuit], into: &b)
        let cables = b.model.allEntities.compactMap { $0.content.cable }
        #expect(Set(cables.map(\.role)) == [.feed, .lighting, .switchLeg])
        // Every run is orthogonal or vertical at the zone, and ends where it should.
        let feed = cables.first { $0.role == .feed }!
        #expect(feed.path.first == Vec3(0, 0, 1800))
        #expect(feed.path.last == Vec3(1000, 1000, 2400))
        let leg = cables.first { $0.role == .switchLeg }!
        #expect(leg.path.last!.z == 1095)
        #expect(abs(leg.path.last!.y - 20) < 0.01)   // inside the wall, 30 behind the face at y 50
        #expect(b.model.allEntities.contains { $0.content.electricalDevice != nil })
        #expect((lengths["Kurs 1"] ?? 0) > 4000)
    }
}
