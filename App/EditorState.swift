import BriscadCore
import BriscadGeometry
import BriscadModel
import BriscadRender
import BriscadTools
import Observation

/// Per-window state that is not part of the document and not owned by the tools.
@MainActor
@Observable
final class EditorState {
    var isPerspective = true
    /// Bumped to ask the viewport to frame the whole model.
    var frameAllRequest = 0
    /// Bumped to ask the viewport for a top-down plan view of the active level.
    var planViewRequest = 0
    /// Value control box: what the user has typed so far.
    var vcbText = ""
    var inspectorTab: InspectorTab = .objects
    var showLevelsEditor = false
}

enum InspectorTab: String, CaseIterable, Identifiable {
    case objects, rooms, layers, compliance, quantities
    var id: String { rawValue }
    var title: String {
        switch self { case .objects: "Objekter"; case .rooms: "Rom"; case .layers: "Lag"; case .compliance: "Kontroll"; case .quantities: "Mengder" }
    }
}

/// Editing operations shared by toolbar and menus.
@MainActor
enum EditActions {
    static func addBox(to env: ToolEnvironment, at point: Vec3? = nil) {
        let document = env.document
        let size = Vec3(600, 600, 600)
        let count = document.model.allEntities.count
        let z = env.activeLevel.elevation
        let origin = point ?? Vec3(Double(count % 6) * 800, Double(count / 6) * 800, z)
        let entity = Entity(name: "Box \(count + 1)", transform: .translation(env.toLocal(origin)), content: .box(size: size))
        let ctx = env.context
        document.perform("Add Box") { tx in tx.insert(entity, parent: ctx) }
        env.selection = [.entity(entity.id)]
    }

    /// Wraps the selected loose geometry into a new group entity.
    static func makeGroup(_ env: ToolEnvironment) {
        let ctx = env.context
        guard let geometry = env.model[ctx]?.geometry else { return }
        var faces = Set<SketchMesh.FaceID>()
        var edges = Set<SketchMesh.EdgeID>()
        for item in env.selection {
            switch item {
            case .face(_, let f): faces.insert(f)
            case .edge(_, let e): edges.insert(e)
            case .entity: break
            }
        }
        for f in faces { edges.formUnion(geometry.edges(of: f)) }
        guard !edges.isEmpty else { return }
        var sub = SketchMesh()
        for e in edges.sorted() {
            let s = geometry.segment(e)
            sub.addLine(from: s.a, to: s.b)
        }
        let group = Entity(name: "Group", content: .group, geometry: sub)
        env.document.perform("Make Group") { tx in
            tx.modifyGeometry(ctx) { g in
                for f in faces { g.eraseFace(f) }
                for e in edges { g.eraseEdge(e) }
            }
            tx.insert(group, parent: ctx)
        }
        env.selection = [.entity(group.id)]
    }

    static func addLevel(_ env: ToolEnvironment) {
        var newID: UUID?
        env.document.perform("Add Level") { tx in
            tx.modifySettings { s in newID = s.addLevel().id }
        }
        env.activeLevelID = newID
    }
}

import Foundation
