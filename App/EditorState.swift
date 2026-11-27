import BriscadCore
import BriscadGeometry
import BriscadModel
import BriscadRender
import Observation

/// Per-window editing state that is not part of the document.
@MainActor
@Observable
final class EditorState {
    var selection: Set<EntityID> = []
    var hover: EntityID?
    var isPerspective = true
    /// Bumped to ask the viewport to frame the whole model.
    var frameAllRequest = 0

    func select(_ id: EntityID?, extend: Bool) {
        guard let id else {
            if !extend { selection.removeAll() }
            return
        }
        if extend {
            if selection.contains(id) { selection.remove(id) } else { selection.insert(id) }
        } else {
            selection = [id]
        }
    }
}

/// Editing operations shared by toolbar, menus and keyboard.
@MainActor
enum EditActions {
    static func addBox(to document: Document, editor: EditorState, at point: Vec3? = nil) {
        let size = Vec3(600, 600, 600)
        let count = document.model.allEntities.count
        let origin = point ?? Vec3(Double(count % 6) * 800, Double(count / 6) * 800, 0)
        let entity = Entity(name: "Box \(count + 1)", transform: .translation(origin), content: .box(size: size))
        document.perform("Add Box") { tx in tx.insert(entity) }
        editor.selection = [entity.id]
    }

    static func deleteSelection(in document: Document, editor: EditorState) {
        guard !editor.selection.isEmpty else { return }
        let ids = editor.selection
        document.perform("Delete") { tx in
            for id in ids { tx.remove(id) }
        }
        editor.selection.removeAll()
    }

    static func moveSelection(in document: Document, editor: EditorState, by delta: Vec3) {
        guard !editor.selection.isEmpty else { return }
        let ids = editor.selection
        document.perform("Move") { tx in
            for id in ids {
                guard let e = tx.model[id] else { continue }
                var t = e.transform
                t.translation += delta
                tx.setTransform(id, t)
            }
        }
    }
}
