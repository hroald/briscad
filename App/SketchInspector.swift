import BriscadCore
import BriscadGeometry
import BriscadModel
import BriscadParametric
import BriscadTools
import SwiftUI

/// Constraints of a sketch, editable; walls regenerate on every change.
struct SketchProperties: View {
    let env: ToolEnvironment
    let entity: Entity
    let sketch: Sketch2D

    var body: some View {
        let solved = SketchSolver.solve(sketch)
        Form {
            TextField("Navn", text: Binding(
                get: { entity.name },
                set: { new in env.document.perform("Rename") { tx in tx.setName(entity.id, new) } }
            ))
            Section("Skisse") {
                LabeledContent("Linjer", value: "\(sketch.lines.count)")
                LabeledContent("Betingelser", value: "\(sketch.constraints.count)")
                LabeledContent("Løst", value: solved.converged ? "ja" : String(format: "nei (avvik %.1f mm)", solved.maxResidual))
                Toggle("Lag vegger automatisk", isOn: Binding(get: { env.defaults.sketchAutoWalls }, set: { env.defaults.sketchAutoWalls = $0 }))
                LengthField("Veggtykkelse", value: sketch.wallThickness) { v in update { $0.wallThickness = max(10, v) } }
                LengthField("Vegghøyde", value: sketch.wallHeight) { v in update { $0.wallHeight = max(10, v) } }
                Toggle("Yttervegger", isOn: Binding(get: { sketch.wallsAreExterior }, set: { v in update { $0.wallsAreExterior = v } }))
                Button("Lag / oppdater vegger") { SketchWalls.update(env, entity: entity.id) { _ in } }
            }
            Section("Linjer") {
                ForEach(Array(sketch.lines.enumerated()), id: \.element.id) { i, line in
                    let length = sketch.lineLength(line.id)
                    let constrained = sketch.constraints.contains { if case .length(let l, _) = $0 { return l == line.id } else { return false } }
                    HStack {
                        Text("Linje \(i + 1)")
                        Spacer()
                        LengthField("", value: length) { v in update { $0.setLength(line.id, max(1, v)) } }
                            .frame(width: 110)
                        Image(systemName: constrained ? "lock.fill" : "lock.open")
                            .foregroundStyle(constrained ? .primary : .tertiary)
                            .help(constrained ? "Målsatt" : "Fri lengde")
                    }
                }
            }
            Section("Betingelser") {
                ForEach(Array(sketch.constraints.enumerated()), id: \.offset) { i, c in
                    HStack {
                        Text(c.title)
                        Spacer()
                        Button(role: .destructive) { update { $0.constraints.remove(at: i) } } label: { Image(systemName: "trash") }
                            .buttonStyle(.borderless)
                    }
                }
                if sketch.constraints.isEmpty { Text("Ingen betingelser.").foregroundStyle(.secondary) }
            }
        }
        .formStyle(.grouped)
    }

    private func update(_ body: @escaping (inout Sketch2D) -> Void) {
        SketchWalls.update(env, entity: entity.id, body)
    }
}
