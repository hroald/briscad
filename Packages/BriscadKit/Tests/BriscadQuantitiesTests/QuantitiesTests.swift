import BriscadCore
import BriscadGeometry
import BriscadParametric
import BriscadQuantities
import Foundation
import Testing

@Suite struct QuantitiesTests {
    @Test func wallFraming() {
        var spec = WallSpec(points: [Vec2(0, 0), Vec2(3600, 0)], thickness: 100, height: 2400)
        spec.openings = [.door(segment: 0, offset: 1000)]
        let bom = WallQuantities.bill(for: spec, name: "Vegg", construction: .interior)
        let studs = bom.parts.filter { $0.name == "Stender" }.first!
        #expect(studs.quantity == 7)                  // floor(3552/600)+2
        #expect(Tolerance.equal(studs.length, 2400 - 96))
        #expect(bom.parts.contains { $0.name.hasPrefix("Losholt over") })
        let bunnsvill = bom.parts.first { $0.name == "Bunnsvill" }!
        #expect(Tolerance.equal(bunnsvill.length, 3600 - 900))
        let gips = bom.parts.filter { $0.isSheet }
        #expect(gips.count == 2)                      // one entry per side
        #expect(gips[0].quantity == 3)                // ceil(3600/1200) × ceil(2400/2400)
        #expect(bom.items.contains { $0.name.hasPrefix("Mineralull") })
    }

    @Test func stairParts() {
        let spec = StairSpec(kind: .lShaped, totalRise: 2700, width: 900, balusters: true)
        let bom = StairQuantities.bill(for: spec, name: "Trapp")
        let treads = bom.parts.first { $0.name == "Inntrinn" }!
        #expect(treads.quantity == 13)
        #expect(bom.parts.filter { $0.name.hasPrefix("Vange") }.count == 2)
        #expect(bom.parts.contains { $0.name == "Repos plate" })
        #expect(bom.parts.first { $0.name == "Spiler" }!.quantity > 10)
        #expect(!StairQuantities.bill(for: StairSpec(kind: .lShaped), name: "T").parts.contains { $0.name == "Spiler" })
    }

    @Test func railingAndSkirtingParts() {
        let rail = RailingSpec(path: [Vec2(0, 0), Vec2(3000, 0)], height: 1000)
        let out = RailingGenerator.generate(rail)
        #expect(out.posts == 4)                       // three bays of 1000
        let bom = RailingQuantities.bill(for: rail, name: "R")
        #expect(bom.parts.first { $0.name == "Spile" }!.quantity == out.balusters)
        // Balusters keep the clear gap at or under the specified 95 mm.
        let clear = 1000.0 - 70
        let n = Double(out.balusters / 3)
        #expect((clear - n * 25) / (n + 1) <= 95.01)
        let glass = RailingQuantities.bill(for: RailingSpec(path: [Vec2(0, 0), Vec2(2400, 0)], infill: .glass), name: "G")
        #expect(glass.items.filter { $0.name.hasPrefix("Herdet") }.count == 2)

        let room = SkirtingSpec(path: [Vec2(0, 0), Vec2(4000, 0), Vec2(4000, 3000), Vec2(0, 3000)], gaps: [Vec2(1000, 900)])
        #expect(abs(room.length - (14000 - 900)) < 0.01)
        #expect(SkirtingQuantities.bill(for: room, name: "L").parts.count == 5)
    }

    @Test func linearNestingUsesStockWell() {
        let parts = [Part(name: "Stender", material: "C24", thickness: 48, width: 98, length: 2304, quantity: 5, source: "v"),
                     Part(name: "Svill", material: "C24", thickness: 48, width: 98, length: 1200, quantity: 2, source: "v")]
        let r = LinearNesting.nest(parts, material: "C24")
        // Five 2304 studs each need their own 2400 bar; the 1200 pieces cannot share a
        // 2400 bar once the kerf is counted, so they take 2400 + 2400 — or share if they fit.
        #expect(r.stocks.count >= 6 && r.stocks.count <= 7)
        #expect(r.utilisation > 0.8)
        #expect(r.stocks.allSatisfy { $0.waste >= 0 })
    }

    @Test func sheetNestingPacksCabinetPanels() {
        let parts = [Part(name: "Side", material: "Melamin 18", thickness: 18, width: 580, length: 720, quantity: 4, isSheet: true, source: "k"),
                     Part(name: "Bunn", material: "Melamin 18", thickness: 18, width: 564, length: 580, quantity: 2, isSheet: true, source: "k"),
                     Part(name: "Dør", material: "Melamin 18", thickness: 18, width: 597, length: 717, quantity: 2, isSheet: true, source: "k")]
        let r = SheetNesting.nest(parts, material: "Melamin 18", sheetWidth: 1220, sheetHeight: 2440)
        let placed = r.sheets.reduce(0) { $0 + $1.placements.count }
        #expect(placed == 8)
        #expect(r.sheets.count == 2)
        for s in r.sheets {
            for p in s.placements {
                #expect(p.x + p.width <= s.width + 0.01 && p.y + p.height <= s.height + 0.01)
            }
            for (i, a) in s.placements.enumerated() {
                for b in s.placements[(i + 1)...] {
                    let overlap = a.x < b.x + b.width && b.x < a.x + a.width && a.y < b.y + b.height && b.y < a.y + a.height
                    #expect(!overlap)
                }
            }
        }
    }

    @Test func csvHasHeaderAndRows() {
        let spec = WallSpec(points: [Vec2(0, 0), Vec2(2400, 0)], thickness: 100, height: 2400)
        let csv = WallQuantities.bill(for: spec, name: "V").csv()
        #expect(csv.hasPrefix("Type;Kilde;Navn"))
        #expect(csv.split(separator: "\n").count > 4)
    }
}
