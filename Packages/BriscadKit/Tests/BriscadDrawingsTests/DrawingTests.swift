import BriscadCore
import BriscadDrawings
import BriscadGeometry
import BriscadModel
import BriscadParametric
import Foundation
import PDFKit
import Testing

@Suite struct PlanDrawingTests {
    @MainActor
    func sample() -> Model {
        var model = Model()
        var b = TransactionBuilder.standalone(model)
        var ext = WallSpec(points: [Vec2(125, 125), Vec2(7875, 125), Vec2(7875, 5875), Vec2(125, 5875)], closed: true, thickness: 250, height: 2400, isExterior: true)
        ext.openings = [.door(segment: 0, offset: 500, width: 1000), .window(segment: 0, offset: 3000, width: 1200, height: 1200, sill: 900)]
        b.insert(Entity(name: "Ytter", content: .parametric(.wall(ext))))
        var part = WallSpec(points: [Vec2(4000, 200), Vec2(4000, 5800)], thickness: 100, height: 2400)
        part.openings = [.door(segment: 0, offset: 2000, width: 800)]
        b.insert(Entity(name: "Inner", content: .parametric(.wall(part))))
        b.insert(Entity(name: "Trapp", content: .parametric(.stair(StairSpec(kind: .lShaped, origin: Vec2(1500, 1000), direction: .pi / 2, totalRise: 2700)))))
        b.modifySettings { $0.rooms = [RoomAnnotation(anchor: Vec2(2000, 3000), name: "Stue", usage: .oppholdsrom)] }
        model = b.model
        return model
    }

    @Test @MainActor func pageHasWallsOpeningsAndLabels() {
        let pages = PlanDrawing.pages(for: sample())
        #expect(pages.count == 1)
        let items = pages[0].items
        let polygons = items.filter { if case .polygon = $0 { true } else { false } }
        // Door swings are quarter arcs; the north arrow's ring is a full circle.
        let arcs = items.filter { if case .arc(_, _, let a, let b, _) = $0 { abs(b - a) < 6 } else { false } }
        let texts = items.compactMap { if case .text(let s, _, _, _, _) = $0 { s } else { nil } }
        #expect(polygons.count >= 2 + 3)   // two wall footprints + three opening white-outs
        #expect(arcs.count == 2)           // two door swings
        #expect(texts.contains("STUE"))
        #expect(texts.contains("N"))
        #expect(texts.contains("OPP"))
        #expect(texts.contains { $0.hasPrefix("Målestokk 1:") })
        // Everything inside the page.
        for item in items {
            if case .text(_, let at, _, _, _) = item { #expect(at.x >= 0 && at.x <= 420 && at.y >= 0 && at.y <= 297) }
        }
    }

    @Test @MainActor func writesMultiPagePDF() throws {
        var model = sample()
        var b = TransactionBuilder.standalone(model)
        b.modifySettings { _ = $0.addLevel() }
        b.insert(Entity(name: "Upper", content: .parametric(.wall(WallSpec(points: [Vec2(125, 125), Vec2(7875, 125), Vec2(7875, 5875), Vec2(125, 5875)], closed: true, thickness: 250, height: 2400, baseZ: 2800, isExterior: true)))))
        model = b.model
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("briscad-plan-\(UUID().uuidString).pdf")
        try PDFExporter.write(PlanDrawing.pages(for: model), to: url)
        let doc = PDFDocument(url: url)
        #expect(doc?.pageCount == 2)
        #expect(((try? Data(contentsOf: url))?.count ?? 0) > 2000)
        try? FileManager.default.removeItem(at: url)
    }
}


@Suite struct ElevationTests {
    @Test @MainActor func facadesShowWallsAndOpenings() {
        var model = Model()
        var b = TransactionBuilder.standalone(model)
        var ext = WallSpec(points: [Vec2(125, 125), Vec2(7875, 125), Vec2(7875, 5875), Vec2(125, 5875)], closed: true, thickness: 250, height: 2400, isExterior: true)
        ext.openings = [.window(segment: 0, offset: 3000, width: 1200, height: 1200, sill: 900)]
        b.insert(Entity(name: "Ytter", content: .parametric(.wall(ext))))
        b.insert(Entity(name: "Tak", content: .parametric(.roof(RoofSpec(origin: .zero, size: Vec2(8000, 6000), eaveHeight: 2400, baseZ: 0)))))
        model = b.model
        let pages = ElevationDrawing.facades(for: model)
        #expect(pages.count == 4)
        let south = pages.first { $0.title == "Fasade sør" }!
        let polys = south.items.filter { if case .polygon = $0 { true } else { false } }
        let lines = south.items.filter { if case .line = $0 { true } else { false } }
        #expect(polys.count > 10)
        #expect(lines.count > 10)
        // The south facade sees the window reveals: a hole outline near the window position.
        let texts = south.items.compactMap { if case .text(let s, _, _, _, _) = $0 { s } else { nil } }
        #expect(texts.contains { $0.hasPrefix("Målestokk") })
    }
}

import BriscadModel
import BriscadParametric

@Suite struct KitchenElevationTests {
    @Test func runsAreGroupedAndCoded() {
        var b = TransactionBuilder.standalone(Model())
        var x = 0.0
        for spec in [CabinetSpec(kind: .sinkBase, width: 800), CabinetSpec(kind: .dishwasher, width: 600), CabinetSpec(kind: .drawerBase, width: 600)] {
            b.insert(Entity(name: spec.kind.title, transform: .translation(Vec3(x, 0, 0)), content: .parametric(.cabinet(spec))))
            x += spec.width
        }
        b.insert(Entity(name: "Overskap", transform: .translation(Vec3(0, 260, 0)), content: .parametric(.cabinet(CabinetSpec(kind: .wall, width: 800)))))
        b.insert(Entity(name: "Øy", transform: .translation(Vec3(2000, -2000, 0)) * .rotation(angle: .pi, axis: .unitZ), content: .parametric(.cabinet(CabinetSpec(kind: .hobBase, width: 800)))))
        let runs = KitchenElevation.runs(in: b.model)
        #expect(runs.count == 2)
        let wall = runs.first { $0.cabinets.count == 4 }!
        #expect(abs(wall.length - 2000) < 0.01)
        #expect(KitchenElevation.code(CabinetSpec(kind: .sinkBase, width: 800)) == "BV80")
        let page = KitchenElevation.page(for: wall, number: 1, options: .init())
        let texts = page.items.compactMap { if case .text(let s, _, _, _, _) = $0 { s } else { nil } }
        #expect(texts.contains("BV80") && texts.contains("OPM60") && texts.contains("O80"))
        #expect(texts.contains("2000"))
    }
}
