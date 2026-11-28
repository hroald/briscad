import BriscadCore
import BriscadGeometry
import BriscadModel
import Foundation
import Testing

@Suite struct MeshBlobTests {
    @Test func largeMeshesAreStoredOnceAsBinaryAndRoundTrip() throws {
        var big = TriMesh()
        for i in 0..<500 {   // 500 boxes: 12 000 vertices, over the threshold
            big.append(TriMesh.box(origin: Vec3(Double(i) * 10, 0, 0), size: Vec3(5, 5, 5)))
        }
        big.uvs = big.positions.map { Vec2($0.x / 100, $0.y / 100) }
        var b = TransactionBuilder.standalone(Model())
        b.insert(Entity(name: "A", content: .mesh(big)))
        b.insert(Entity(name: "B", transform: .translation(Vec3(0, 1000, 0)), content: .mesh(big)))
        let wrapper = try ModelFile.write(b.model)
        let meshes = wrapper.fileWrappers?[ModelFile.meshesDirectoryName]?.fileWrappers ?? [:]
        #expect(meshes.count == 1)                        // two copies, one file
        let back = try ModelFile.read(wrapper)
        let m = back.allEntities.first { $0.name == "B" }!.content.mesh()!
        #expect(m.positions.count == big.positions.count && m.indices == big.indices)
        #expect(abs(m.uvs[100].x - big.uvs[100].x) < 1e-4)
    }
}
