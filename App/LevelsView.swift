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
