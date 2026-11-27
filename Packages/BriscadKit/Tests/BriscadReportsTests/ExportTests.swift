import BriscadCore
import BriscadGeometry
import BriscadIO
import BriscadModel
import BriscadParametric
import BriscadQuantities
import BriscadReports
import Foundation
import Testing

@Suite struct ExportTests {
    func model() -> Model {
        var b = TransactionBuilder.standalone(Model())
        var w = WallSpec(points: [Vec2(0, 0), Vec2(4000, 0), Vec2(4000, 3000), Vec2(0, 3000)], closed: true, thickness: 200, height: 2400)
        w.openings = [.door(segment: 0, offset: 500, width: 900), .window(segment: 1, offset: 800, width: 1200, height: 1200, sill: 900)]
        b.insert(Entity(name: "Vegg", content: .parametric(.wall(w))))
        b.insert(Entity(name: "Skap", transform: .translation(Vec3(200, 2200, 0)), content: .parametric(.cabinet(CabinetSpec(kind: .drawerBase, width: 600)))))
        b.modifySettings { $0.rooms = [RoomAnnotation(anchor: Vec2(2000, 1500), name: "Kjøkken", usage: .kjokken)] }
        return b.model
    }

    @Test func ifcHasSpatialStructureElementsAndSpaces() {
        let text = IFCExporter.text(model(), projectName: "Prøve")
        #expect(text.hasPrefix("ISO-10303-21;"))
        #expect(text.contains("FILE_SCHEMA(('IFC4'))"))
        #expect(text.contains("IFCPROJECT(") && text.contains("IFCBUILDINGSTOREY("))
        #expect(text.components(separatedBy: "IFCDOOR(").count == 2)
        #expect(text.components(separatedBy: "IFCWINDOW(").count == 2)
        #expect(text.contains("IFCSPACE(") && text.contains("'NetFloorArea'"))
        #expect(text.contains("Pr\\X2\\00F8\\X0\\ve"))           // ø escaped
        // Every reference points at a defined entity.
        let defined = Set(text.split(separator: "\n").compactMap { $0.split(separator: "=").first.flatMap { $0.hasPrefix("#") ? String($0) : nil } })
        let refs = text.matches(of: /#\d+/).map { String($0.output) }
        #expect(refs.allSatisfy { defined.contains($0) })
    }

    @Test func globalIDsAre22CharactersAndUnique() {
        let ids = (0..<200).map { _ in IFCExporter.globalID(UUID()) }
        #expect(ids.allSatisfy { $0.count == 22 })
        #expect(Set(ids).count == 200)
        #expect(IFCExporter.globalID(UUID(uuidString: "00000000-0000-0000-0000-000000000000")!) == String(repeating: "0", count: 22))
    }

    @Test func workbookAndCost() throws {
        let sheets = Reports.quantitiesWorkbook(model: model())
        #expect(sheets.map(\.name) == ["Kappliste", "Varer", "Kostnadsoverslag", "Romliste"])
        let entries = try XLSXWriter.data(sheets)
        #expect(entries.contains { $0.name == "xl/worksheets/sheet4.xml" })
        let rooms = String(data: entries.first { $0.name == "xl/worksheets/sheet4.xml" }!.data, encoding: .utf8)!
        #expect(rooms.contains("Kjøkken"))
        let cost = CostEstimate.estimate(model())
        #expect(cost.total > 0)
        #expect(CostEstimate.price(for: "Front MDF malt 18 mm", in: PriceEntry.defaults) == 420)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("briscad-test.xlsx")
        try XLSXWriter.write(sheets, to: url)
        let data = try Data(contentsOf: url)
        #expect(data.prefix(2) == Data([0x50, 0x4B]))             // PK zip
    }

    @Test func gltfIsValidBinary() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("briscad-test.glb")
        try GLTFExporter.write(model(), to: url)
        let d = try Data(contentsOf: url)
        func u32(_ o: Int) -> UInt32 { d.subdata(in: o..<o + 4).withUnsafeBytes { $0.load(as: UInt32.self) } }
        #expect(u32(0) == 0x46546C67 && u32(4) == 2 && Int(u32(8)) == d.count)
        let json = try JSONSerialization.jsonObject(with: d.subdata(in: 20..<20 + Int(u32(12)))) as! [String: Any]
        #expect((json["meshes"] as! [Any]).count == 2)
    }

    @Test func labelsOnePerPiece() {
        let pieces = ModelQuantities.bill(for: model()).mergedParts.reduce(0) { $0 + $1.quantity }
        let pages = Reports.labelPages(model: model(), projectName: "P")
        #expect(pages.count == (pieces + 23) / 24)
    }
}

@Suite struct FloorFinishTests {
    @Test func finishCoversOneRoomAndCountsSquareMetres() {
        var b = TransactionBuilder.standalone(Model())
        b.insert(Entity(name: "Vegg", content: .parametric(.wall(WallSpec(points: [Vec2(0, 0), Vec2(6000, 0), Vec2(6000, 4000), Vec2(0, 4000)], closed: true, thickness: 200, height: 2400)))))
        b.insert(Entity(name: "Skille", content: .parametric(.wall(WallSpec(points: [Vec2(3000, 0), Vec2(3000, 4000)], thickness: 100, height: 2400)))))
        b.modifySettings { $0.rooms = [RoomAnnotation(anchor: Vec2(1500, 2000), name: "Stue")] }
        let oak = MaterialLibrary.material("oak-floor")!
        #expect(FloorFinish.apply(oak, roomNamed: "Stue", into: &b) != nil)
        #expect(FloorFinish.apply(oak, roomNamed: "Stue", into: &b) != nil)          // replaces, not adds
        let finishes = b.model.allEntities.filter { $0.content.slab?.construction == .finish }
        #expect(finishes.count == 1)
        let slab = finishes[0].content.slab!
        #expect(abs(slab.area / 1_000_000 - 2.85 * 3.8) < 0.01)
        let bill = ModelQuantities.bill(for: b.model)
        #expect(bill.items.contains { $0.name.hasPrefix("Gulvbelegg") && $0.unit == "m²" })
    }
}
