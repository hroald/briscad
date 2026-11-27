import BriscadGeometry
import BriscadIO
import BriscadModel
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
