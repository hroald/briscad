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
}
