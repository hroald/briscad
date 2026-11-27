import BriscadCore
import BriscadGeometry
import BriscadModel
import BriscadParametric
import BriscadRules
import Foundation
import Testing

@Suite struct ExprTests {
    @Test func arithmeticAndComparison() throws {
        let facts: Facts = ["a": .number(2), "b": .number(3)]
        #expect(try Expr.parse("a + b * 2").evaluate(facts) == .number(8))
        #expect(try Expr.parse("(a + b) * 2 >= 10").evaluate(facts) == .bool(true))
        #expect(try Expr.parse("a / 0 > 1000").evaluate(facts) == .bool(true))
        #expect(try Expr.parse("-a < 0").evaluate(facts) == .bool(true))
    }

    @Test func logicAndMembership() throws {
        let facts: Facts = ["usage": .string("soverom"), "ok": .bool(false), "h": .number(2.5)]
        #expect(try Expr.parse("usage in [\"soverom\", \"oppholdsrom\"] and not ok").evaluate(facts) == .bool(true))
        #expect(try Expr.parse("ok || h >= 2.4").evaluate(facts) == .bool(true))
        #expect(try Expr.parse("usage == 'bad'").evaluate(facts) == .bool(false))
        #expect(try Expr.parse("min(h, 3) == 2.5 and max(h, 3) == 3").evaluate(facts) == .bool(true))
    }

    @Test func errors() {
        #expect(throws: ExprError.self) { try Expr.parse("a +") }
        #expect(throws: ExprError.unknownIdentifier("zz")) { try Expr.parse("zz > 1").evaluate([:]) }
    }
}

@Suite struct RuleEngineTests {
    @Test func bundledRuleSetParses() throws {
        let set = try RuleSet.bundled("tek17")
        #expect(set.rules.count >= 10)
        for r in set.rules {
            #expect((try? Expr.parse(r.check)) != nil, "check of \(r.id) must parse")
            if let w = r.when { #expect((try? Expr.parse(w)) != nil, "when of \(r.id) must parse") }
        }
    }

    @Test func messageRendering() {
        let facts: Facts = ["name": .string("Stue"), "glass_ratio": .number(0.07), "area": .number(18.25)]
        let s = RuleEngine.render("{name}: {glass_ratio:pct} av {area:m2} ({missing})", facts)
        #expect(s == "Stue: 7 % av 18.25 m² (?)")
    }

    /// A 6×4 m dwelling: left room with a big window, right room without.
    @MainActor
    func sampleModel(tilgjengelig: Bool = false) -> Model {
        var model = Model()
        var b = TransactionBuilder.standalone(model)
        var exterior = WallSpec(points: [Vec2(0, 0), Vec2(6000, 0), Vec2(6000, 4000), Vec2(0, 4000)], closed: true, thickness: 200, height: 2400)
        exterior.openings = [
            .window(segment: 0, offset: 800, width: 1400, height: 1300, sill: 800),   // left room, 1.82 m²
            .door(segment: 2, offset: 500, width: 1000),                                // entrance into right room (segment runs right to left)
        ]
        b.insert(Entity(name: "Yttervegg", content: .parametric(.wall(exterior))))
        var partition = WallSpec(points: [Vec2(3000, 0), Vec2(3000, 4000)], thickness: 100, height: 2400)
        partition.openings = [.door(segment: 0, offset: 1500, width: 800)]
        b.insert(Entity(name: "Innervegg", content: .parametric(.wall(partition))))
        b.modifySettings { s in
            s.rooms = [
                RoomAnnotation(anchor: Vec2(1500, 2000), name: "Soverom", usage: .soverom, beds: 2),
                RoomAnnotation(anchor: Vec2(4500, 2000), name: "Bad", usage: .bad),
            ]
            s.compliance.tilgjengeligBoenhet = tilgjengelig
        }
        model = b.model
        return model
    }

    @Test @MainActor func roomFactsAndResults() throws {
        let model = sampleModel()
        let snap = FactsBuilder.build(model)
        #expect(snap.rooms.count == 2)
        let soverom = snap.subjects.first { $0.name == "Soverom" }!
        #expect(soverom.facts["usage"] == .string("soverom"))
        #expect(soverom.facts["window_count"] == .number(1))
        #expect(soverom.facts["door_count"] == .number(1))
        #expect(soverom.facts["has_escape_window"] == .bool(true))
        #expect(soverom.facts["height"] == .number(2.4))
        if case .number(let ratio)? = soverom.facts["glass_ratio"] { #expect(ratio > 0.1) } else { Issue.record("no glass ratio") }
        let bad = snap.subjects.first { $0.name == "Bad" }!
        #expect(bad.facts["window_count"] == .number(0))
        #expect(bad.facts["door_count"] == .number(2))

        let (_, results) = FactsBuilder.evaluate(model)
        #expect(!results.isEmpty)
        let daylight = results.filter { $0.rule.id == "tek17-13-7-dagslys" }
        #expect(daylight.count == 1)  // only the bedroom is varig opphold
        #expect(daylight[0].status == .pass)
        let escape = results.first { $0.rule.id == "tek17-11-13-romningsvindu" }!
        #expect(escape.status == .pass)
        let bod = results.first { $0.rule.id == "tek17-12-10-bod" }!
        #expect(bod.status == .fail)
        // Door width rules only apply in a tilgjengelig boenhet.
        #expect(results.filter { $0.rule.id.hasPrefix("tek17-12-13") }.isEmpty)
    }

    @Test @MainActor func tilgjengeligBoenhetRules() throws {
        let model = sampleModel(tilgjengelig: true)
        let (_, results) = FactsBuilder.evaluate(model)
        let inner = results.filter { $0.rule.id == "tek17-12-13-dor-innvendig" }
        #expect(inner.count == 1)
        #expect(inner[0].status == .fail)   // 800 opening - 100 = 700 < 760
        let entrance = results.filter { $0.rule.id == "tek17-12-13-inngangsdor" }
        #expect(entrance.count == 1)
        #expect(entrance[0].status == .pass)  // 1000 - 100 = 900 >= 860
        let circle = results.first { $0.rule.id == "tek17-12-9-bad-snusirkel" }!
        #expect(circle.status == .pass)       // 2.85 × 3.8 m room
        #expect(results.contains { $0.message.contains("Bad") && $0.status == .fail } == false)
    }

    @Test @MainActor func stairHeadroomRailingsAndKitchen() throws {
        var b = TransactionBuilder.standalone(Model())
        // A straight stair under a slab whose opening stops 1.2 m short of the top.
        b.insert(Entity(name: "Trapp", content: .parametric(.stair(StairSpec(kind: .straight, origin: Vec2(0, 0), totalRise: 2700, width: 900,
                                                                                    handrailLeft: true, handrailRight: true, balusters: true, balusterGap: 120)))))
        b.insert(Entity(name: "Dekke", content: .parametric(.slab(SlabSpec(outline: [Vec2(-1000, -1000), Vec2(6000, -1000), Vec2(6000, 2000), Vec2(-1000, 2000)],
                                                                            holes: [[Vec2(1200, -10), Vec2(5000, -10), Vec2(5000, 910), Vec2(1200, 910)]], thickness: 250, topZ: 2700)))))
        b.insert(Entity(name: "Galleri", content: .parametric(.railing(RailingSpec(path: [Vec2(0, 2000), Vec2(3000, 2000)], baseZ: 2700, height: 900)))))
        b.insert(Entity(name: "Balkong", content: .parametric(.railing(RailingSpec(path: [Vec2(0, 3000), Vec2(3000, 3000)], height: 1000, infill: .horizontalBars, location: .balcony)))))
        // Kitchen: a run against nothing, an island 1000 in front of it.
        b.insert(Entity(name: "Vask", transform: .translation(Vec3(0, 6000, 0)), content: .parametric(.cabinet(CabinetSpec(kind: .sinkBase, width: 800)))))
        b.insert(Entity(name: "Øy", transform: .translation(Vec3(800, 5000, 0)) * .rotation(angle: .pi, axis: .unitZ),
                        content: .parametric(.cabinet(CabinetSpec(kind: .hobBase, width: 800)))))
        let (_, results) = FactsBuilder.evaluate(b.model)
        func status(_ rule: String, _ subject: String) -> RuleResult.Status? { results.first { $0.rule.id == rule && $0.subjectName == subject }?.status }
        #expect(status("tek17-12-14-fri-hoyde", "Trapp") == .fail)
        #expect(status("tek17-12-15-trapp-spiler", "Trapp") == .fail)
        #expect(status("tek17-12-15-hoyde", "Galleri") == .fail)
        #expect(status("tek17-12-15-klatring", "Balkong") == .fail)
        #expect(status("tek17-12-15-apning", "Galleri") == .pass)
        #expect(status("ergo-kjokken-gang", "Vask") == .fail)          // island front at y 5000, 1000 in front of the sink
        #expect(status("ergo-benkehoyde", "Vask") == .pass)
        #expect(status("ergo-ventilator-hoyde", "Øy") == .pass)       // downdraft hob
        let stair = FactsBuilder.build(b.model).subjects.first { $0.name == "Trapp" }!
        if case .number(let h)? = stair.facts["headroom"] { #expect(h < 2000 && h > 0) } else { Issue.record("no headroom") }
    }

    @Test func turningCircle() {
        #expect(Polygon2.rectangle(width: 1600, height: 1600).fitsCircle(diameter: 1500))
        #expect(!Polygon2.rectangle(width: 1400, height: 3000).fitsCircle(diameter: 1500))
    }
}
