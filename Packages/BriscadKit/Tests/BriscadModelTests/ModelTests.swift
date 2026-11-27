import BriscadCore
import BriscadGeometry
import BriscadModel
import Foundation
import Testing

@Suite @MainActor struct DocumentTests {
    @Test func insertAndUndo() {
        let um = UndoManager()
        um.groupsByEvent = false
        let doc = Document()
        doc.undoManager = um
        let id = doc.perform("Add box") { tx in
            tx.insert(Entity(name: "Box", content: .box(size: Vec3(1, 1, 1))))
        }
        #expect(id != nil)
        #expect(doc.model.allEntities.count == 1)
        #expect(um.canUndo)
        um.undo()
        #expect(doc.model.allEntities.isEmpty)
        #expect(um.canRedo)
        um.redo()
        #expect(doc.model.allEntities.count == 1)
    }

    @Test func removeSubtreeAndUndoRestoresOrder() {
        let um = UndoManager()
        um.groupsByEvent = false
        let doc = Document()
        doc.undoManager = um
        var groupID = EntityID()
        doc.perform("Build") { tx in
            groupID = tx.insert(Entity(name: "G", content: .group))
            tx.insert(Entity(name: "A", content: .box(size: Vec3(1, 1, 1))), parent: groupID)
            tx.insert(Entity(name: "B", content: .box(size: Vec3(1, 1, 1))), parent: groupID)
            tx.insert(Entity(name: "Last", content: .box(size: Vec3(1, 1, 1))))
        }
        let before = doc.model
        doc.perform("Delete") { tx in tx.remove(groupID) }
        #expect(doc.model[groupID] == nil)
        #expect(doc.model.allEntities.count == 1)
        um.undo()
        #expect(doc.model == before)
        #expect(doc.model.root.children.first == groupID)
    }

    @Test func emptyTransactionIsNotRecorded() {
        let doc = Document()
        let tx = doc.perform("Nothing") { _ in }
        #expect(tx == nil)
        #expect(doc.generation == 0)
    }

    @Test func worldTransformComposes() {
        let doc = Document()
        var child = EntityID()
        doc.perform("Build") { tx in
            let g = tx.insert(Entity(name: "G", transform: .translation(Vec3(100, 0, 0)), content: .group))
            child = tx.insert(Entity(name: "C", transform: .translation(Vec3(0, 50, 0)), content: .box(size: Vec3(10, 10, 10))), parent: g)
        }
        #expect(doc.model.worldTransform(of: child).translation.isApproximately(Vec3(100, 50, 0)))
        #expect(doc.model.worldBounds(of: child).max.isApproximately(Vec3(110, 60, 10)))
    }

    @Test func pickNearest() {
        let doc = Document()
        var near = EntityID(), far = EntityID()
        doc.perform("Build") { tx in
            far = tx.insert(Entity(name: "Far", transform: .translation(Vec3(0, 0, 0)), content: .box(size: Vec3(100, 100, 100))))
            near = tx.insert(Entity(name: "Near", transform: .translation(Vec3(0, 0, 500)), content: .box(size: Vec3(100, 100, 100))))
        }
        let hit = doc.model.pick(Ray(origin: Vec3(50, 50, 2000), direction: Vec3(0, 0, -1)))
        #expect(hit?.entity == near)
        #expect(hit?.entity != far)
        #expect(Tolerance.equal(hit?.t ?? 0, 1400))
    }

    @Test func fileRoundTrip() throws {
        let doc = Document()
        doc.perform("Build") { tx in
            let g = tx.insert(Entity(name: "Kjøkken", transform: .translation(Vec3(1, 2, 3)), content: .group))
            tx.insert(Entity(name: "Skap", content: .box(size: Vec3(600, 580, 870))), parent: g)
        }
        let wrapper = try ModelFile.write(doc.model)
        let back = try ModelFile.read(wrapper)
        #expect(back == doc.model)
    }

    @Test func rejectsWrongFormat() throws {
        let (_, model) = try ModelFile.encode(Model())
        let bad = try JSONEncoder().encode(ModelFile.Manifest(format: "other"))
        #expect(throws: ModelFile.ReadError.wrongFormat("other")) {
            try ModelFile.decode(manifest: bad, model: model)
        }
    }
}
