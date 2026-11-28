import BriscadCore
import BriscadModel
import BriscadTools
import SwiftUI

/// Floor selector for the toolbar.
struct LevelPicker: View {
    let env: ToolEnvironment
    let editor: EditorState

    var body: some View {
        Menu {
            ForEach(env.model.settings.sortedLevels) { level in
                Button {
                    env.activeLevelID = level.id
                } label: {
                    if level.id == env.activeLevel.id {
                        Label(level.name, systemImage: "checkmark")
                    } else {
                        Text(level.name)
                    }
                }
            }
            Divider()
            Button("Legg til etasje") { EditActions.addLevel(env) }
            Button("Rediger etasjer…") { editor.showLevelsEditor = true }
        } label: {
            Label(env.activeLevel.name, systemImage: "square.stack.3d.up")
        }
        .help("Aktiv etasje: nye vegger tegnes her, rom beregnes per etasje")
    }
}

/// Edit level names, elevations and heights.
struct LevelsEditor: View {
    let env: ToolEnvironment
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Etasjer").font(.headline)
            Form {
                ForEach(env.model.settings.sortedLevels) { level in
                    HStack {
                        TextField("Navn", text: Binding(
                            get: { level.name },
                            set: { v in update(level.id) { $0.name = v } }
                        ))
                        .frame(width: 140)
                        LengthField("Gulv", value: level.elevation) { v in update(level.id) { $0.elevation = v } }
                            .frame(width: 110)
                        LengthField("Høyde", value: level.height) { v in update(level.id) { $0.height = max(100, v) } }
                            .frame(width: 110)
                        Button(role: .destructive) { remove(level.id) } label: { Image(systemName: "trash") }
                            .disabled(env.model.settings.levels.count <= 1)
                    }
                }
            }
            .formStyle(.grouped)
            HStack {
                Button("Legg til etasje") { EditActions.addLevel(env) }
                Spacer()
                Button("Lukk") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding()
        .frame(width: 520, height: 320)
    }

    private func update(_ id: UUID, _ body: @escaping (inout Level) -> Void) {
        env.document.perform("Edit Level") { tx in
            tx.modifySettings { s in
                if let i = s.levels.firstIndex(where: { $0.id == id }) { body(&s.levels[i]) }
            }
        }
    }

    private func remove(_ id: UUID) {
        env.document.perform("Remove Level") { tx in
            tx.modifySettings { s in s.levels.removeAll { $0.id == id } }
        }
        if env.activeLevelID == id { env.activeLevelID = nil }
    }
}

import Foundation


/// Saved views: camera, level and interior cut.
struct ScenesMenu: View {
    let env: ToolEnvironment

    var body: some View {
        Menu {
            ForEach(env.model.settings.scenes) { scene in
                Button(scene.name) { restore(scene) }
            }
            if !env.model.settings.scenes.isEmpty { Divider() }
            Button("Lagre nåværende visning") { saveCurrent() }
            if !env.model.settings.scenes.isEmpty {
                Menu("Slett") {
                    ForEach(env.model.settings.scenes) { scene in
                        Button(scene.name) { env.document.perform("Delete Scene") { tx in tx.modifySettings { $0.scenes.removeAll { $0.id == scene.id } } } }
                    }
                }
            }
        } label: {
            Label("Scener", systemImage: "camera")
        }
        .help("Lagrede visninger")
    }

    private func saveCurrent() {
        let cam = env.camera
        let scene = SavedScene(name: "Scene \(env.model.settings.scenes.count + 1)", target: cam.target, distance: cam.distance, yaw: cam.yaw, pitch: cam.pitch,
                               isPerspective: cam.isPerspective, levelID: env.activeLevel.id, interior: env.interiorView,
                               sectionPoint: env.sectionPlane?.point, sectionNormal: env.sectionPlane?.normal)
        env.document.perform("Save Scene") { tx in tx.modifySettings { $0.scenes.append(scene) } }
    }

    private func restore(_ scene: SavedScene) {
        var cam = env.camera
        cam.target = scene.target
        cam.distance = scene.distance
        cam.yaw = scene.yaw
        cam.pitch = scene.pitch
        cam.isPerspective = scene.isPerspective
        env.pendingCamera = cam
        env.activeLevelID = scene.levelID
        env.interiorView = scene.interior
        if let p = scene.sectionPoint, let n = scene.sectionNormal { env.sectionPlane = SectionPlane(point: p, normal: n) } else { env.sectionPlane = nil }
    }
}
