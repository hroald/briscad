import BriscadDrawings
import BriscadGeometry
import BriscadIO
import BriscadModel
import BriscadParametric
import Foundation
import ModelIO
import Testing

@Suite struct MeshExporterTests {
    @Test @MainActor func exportsOBJ() throws {
        var model = Model()
        var b = TransactionBuilder.standalone(model)
        b.insert(Entity(name: "Box", content: .box(size: Vec3(1000, 2000, 3000))))
        model = b.model
        let asset = MeshExporter.asset(for: model)
        #expect(asset.count == 1)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("briscad-\(UUID().uuidString).obj")
        try MeshExporter.export(model, to: url)
        let text = try String(contentsOf: url, encoding: .utf8)
        #expect(text.contains("v "))
        #expect(text.contains("f "))
        try? FileManager.default.removeItem(at: url)
        #expect(MeshExporter.supportedFormats.contains(.obj))
    }

    @Test @MainActor func usdzRoundTripsThroughModelIO() throws {
        var model = Model()
        var b = TransactionBuilder.standalone(model)
        b.insert(Entity(name: "Vegg 1", content: .box(size: Vec3(4000, 100, 2400))))
        b.insert(Entity(name: "Box", transform: .translation(Vec3(0, 1000, 0)), content: .box(size: Vec3(600, 600, 600))))
        model = b.model
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("briscad-\(UUID().uuidString).usdz")
        try MeshExporter.export(model, to: url)
        let asset = MDLAsset(url: url)
        #expect(asset.count >= 1)
        let meshes = asset.childObjects(of: MDLMesh.self).count
        #expect(meshes >= 2)
        let text = USDExporter.usda(for: model)
        #expect(text.contains("def Mesh \"Vegg_1\""))
        try? FileManager.default.removeItem(at: url)
    }
}


@Suite struct DXFImportTests {
    @Test func parsesLinesPolylinesAndArcs() {
        let dxf = """
        0
        SECTION
        2
        HEADER
        9
        $INSUNITS
        70
        4
        0
        ENDSEC
        0
        SECTION
        2
        ENTITIES
        0
        LINE
        8
        WALLS
        10
        0
        20
        0
        11
        1000
        21
        0
        0
        LWPOLYLINE
        8
        WALLS
        70
        1
        10
        0
        20
        0
        10
        500
        20
        0
        10
        500
        20
        500
        0
        CIRCLE
        8
        DOORS
        10
        100
        20
        100
        40
        50
        0
        ENDSEC
        0
        EOF
        """
        let d = DXFImporter.parse(dxf)
        #expect(d.unitScale == 1)
        #expect(d.layers == ["DOORS", "WALLS"])
        #expect(d.segments.filter { $0.layer == "WALLS" }.count == 4)
        #expect(d.segments.filter { $0.layer == "DOORS" }.count >= 8)
        let entities = DXFImporter.entities(for: d, scale: 1)
        #expect(entities.count == 2)
        let walls = entities.first { $0.name.hasSuffix("WALLS") }!
        #expect(walls.geometry.edges.count == 4)
        #expect(walls.geometry.vertices.count == 4)   // (0,0) shared by the line and the polyline
    }

    @Test @MainActor func roundTripsOurOwnDXF() throws {
        // A plan exported by Briscad, read back: the wall polygons come back as line work.
        var model = Model()
        var b = TransactionBuilder.standalone(model)
        b.insert(Entity(name: "W", content: .parametric(.wall(WallSpec(points: [Vec2(125, 125), Vec2(5875, 125), Vec2(5875, 3875), Vec2(125, 3875)], closed: true, thickness: 250, height: 2400, isExterior: true)))))
        model = b.model
        let page = PlanDrawing.pages(for: model)[0]
        let text = DXFExporter.dxf(page, scale: 100)
        let d = DXFImporter.parse(text)
        #expect(d.segments.count > 20)
        let entities = DXFImporter.entities(for: d)
        #expect(!entities.isEmpty)
    }
}
