import BriscadCore
import BriscadGeometry
import BriscadModel
import BriscadParametric
import BriscadTools
import SwiftUI

/// Parameters of a selected cabinet.
struct CabinetProperties: View {
    let env: ToolEnvironment
    let entity: Entity
    let spec: CabinetSpec

    var body: some View {
        Form {
            TextField("Navn", text: Binding(
                get: { entity.name },
                set: { new in env.document.perform("Rename") { tx in tx.setName(entity.id, new) } }
            ))
            Section("Skap") {
                Picker("Type", selection: Binding(get: { spec.kind }, set: { k in replace(CabinetSpec(kind: k, width: spec.width, baseZ: spec.baseZ)) })) {
                    ForEach(CabinetSpec.Kind.allCases) { Text($0.title).tag($0) }
                }
                LengthField("Bredde", value: spec.width) { v in update("Cabinet width") { $0.width = max(150, v) } }
                LengthField("Dybde", value: spec.depth) { v in update("Cabinet depth") { $0.depth = max(200, v) } }
                LengthField("Høyde (skrog)", value: spec.height) { v in update("Cabinet height") { $0.height = max(200, v) } }
                if spec.kind == .wall {
                    LengthField("Underkant over gulv", value: spec.mountHeight) { v in update("Mount height") { $0.mountHeight = max(0, v) } }
                } else {
                    LengthField("Sokkelhøyde", value: spec.plinthHeight) { v in update("Plinth") { $0.plinthHeight = max(0, v) } }
                    Toggle("Benkeplate", isOn: Binding(get: { spec.hasWorktop }, set: { v in update("Worktop") { $0.hasWorktop = v } }))
                }
                Stepper("Dører: \(spec.doors)", value: Binding(get: { spec.doors }, set: { v in update("Doors") { $0.doors = v } }), in: 0...4)
                Stepper("Skuffer: \(spec.drawers)", value: Binding(get: { spec.drawers }, set: { v in update("Drawers") { $0.drawers = v } }), in: 0...6)
                Stepper("Hyller: \(spec.shelves)", value: Binding(get: { spec.shelves }, set: { v in update("Shelves") { $0.shelves = v } }), in: 0...8)
            }
            Section("Materialer") {
                TextField("Skrog", text: Binding(get: { spec.carcassMaterial }, set: { v in update("Material") { $0.carcassMaterial = v } }))
                TextField("Front", text: Binding(get: { spec.frontMaterial }, set: { v in update("Material") { $0.frontMaterial = v } }))
                TextField("Benkeplate", text: Binding(get: { spec.worktopMaterial }, set: { v in update("Material") { $0.worktopMaterial = v } }))
                LengthField("Platetykkelse", value: spec.panelThickness) { v in update("Panel") { $0.panelThickness = max(8, v) } }
            }
            Section("Deler (\(CabinetGenerator.panels(spec).count))") {
                ForEach(Array(CabinetGenerator.panels(spec).enumerated()), id: \.offset) { _, p in
                    LabeledContent(p.name, value: "\(Int(p.thickness)) × \(Int(p.width)) × \(Int(p.length))")
                        .font(.caption)
                }
            }
        }
        .formStyle(.grouped)
    }

    private func update(_ name: String, _ body: (inout CabinetSpec) -> Void) {
        var s = spec
        body(&s)
        replace(s, name: name)
    }

    private func replace(_ s: CabinetSpec, name: String = "Cabinet") {
        env.document.perform(name) { tx in tx.setContent(entity.id, .parametric(.cabinet(s))) }
    }
}
