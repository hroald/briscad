import BriscadCore
import BriscadGeometry
import BriscadIO
import BriscadModel
import BriscadParametric
import Foundation
import Testing

@Suite struct FurnishingTests {
    @Test func everyFurnitureKindHasAMesh() {
        for k in FurnitureSpec.Kind.allCases {
            let m = FurnitureGenerator.mesh(FurnitureSpec(kind: k))
            #expect(!m.isEmpty, "\(k)")
            let b = m.bounds, s = FurnitureSpec(kind: k)
            // Within its nominal box (curtain track and bed headboard may run a little past it).
            #expect(b.max.z <= s.height + 1, "\(k)")
        }
        for k in LightSpec.Kind.allCases { #expect(!LightGenerator.mesh(LightSpec(kind: k)).isEmpty, "\(k)") }
        #expect(!FireplaceGenerator.mesh(FireplaceSpec()).isEmpty)
    }

    @Test func gltfCarriesLightsAndDropsHiddenTags() throws {
        var model = Model()
        let tag = Tag(name: "Møblering")
        var b = TransactionBuilder.standalone(model)
        b.modifySettings { $0.tags = [tag] }
        var sofa = Entity(name: "Sofa", content: .parametric(.furniture(FurnitureSpec(kind: .sofa))))
        sofa.tag = tag.id
        b.insert(sofa)
        b.insert(Entity(name: "Downlight", transform: .translation(Vec3(0, 0, 2400)), content: .parametric(.light(LightSpec(kind: .downlight)))))
        model = b.model
        func json(_ m: Model) throws -> [String: Any] {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".gltf")
            try GLTFExporter.write(m, to: url)
            return try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
        }
        let shown = try json(model)
        let lights = ((shown["extensions"] as? [String: Any])?["KHR_lights_punctual"] as? [String: Any])?["lights"] as? [[String: Any]]
        #expect(lights?.count == 1)
        #expect(lights?.first?["type"] as? String == "spot")
        #expect((shown["meshes"] as? [[String: Any]])?.contains { $0["name"] as? String == "Sofa" } == true)
        var hidden = TransactionBuilder.standalone(model)
        hidden.modifySettings { $0.tags[0].visible = false }
        let without = try json(hidden.model)
        #expect((without["meshes"] as? [[String: Any]])?.contains { $0["name"] as? String == "Sofa" } == false)
    }
}
