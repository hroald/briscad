import BriscadCore
import BriscadGeometry
import BriscadModel
import BriscadParametric
import BriscadTools
import SwiftUI

/// Parameters of a selected railing.
struct RailingProperties: View {
    let env: ToolEnvironment
    let entity: Entity
    let spec: RailingSpec

    var body: some View {
        let out = RailingGenerator.generate(spec)
        Form {
            TextField("Navn", text: Binding(get: { entity.name }, set: { new in env.document.perform("Rename") { tx in tx.setName(entity.id, new) } }))
            Section("Rekkverk") {
                Picker("Plassering", selection: Binding(get: { spec.location }, set: { v in update("Railing") { $0.location = v } })) {
                    ForEach(RailingSpec.Location.allCases) { Text($0.title).tag($0) }
                }
                Picker("Utfylling", selection: Binding(get: { spec.infill }, set: { v in update("Railing") { $0.infill = v } })) {
                    ForEach(RailingSpec.Infill.allCases) { Text($0.title).tag($0) }
                }
                LengthField("Høyde", value: spec.height) { v in update("Railing height") { $0.height = max(300, v) } }
                LengthField("Fallhøyde", value: spec.fallHeight) { v in update("Fall height") { $0.fallHeight = max(0, v) } }
                LengthField("Stolpeavstand", value: spec.postSpacing) { v in update("Posts") { $0.postSpacing = max(300, v) } }
                LengthField("Stolpe", value: spec.postSize) { v in update("Posts") { $0.postSize = max(20, v) } }
                if spec.infill != .glass {
                    LengthField("Spilebredde", value: spec.balusterWidth) { v in update("Balusters") { $0.balusterWidth = max(10, v) } }
                    LengthField("Åpning", value: spec.balusterGap) { v in update("Balusters") { $0.balusterGap = max(10, v) } }
                }
            }
            Section("Beregnet") {
                LabeledContent("Lengde", value: String(format: "%.0f mm", spec.length))
                LabeledContent("Stolper", value: "\(out.posts)")
                if spec.infill == .glass {
                    LabeledContent("Glassfelt", value: "\(out.glassPanels.count)")
                } else {
                    LabeledContent(spec.infill == .balusters ? "Spiler" : "Stag", value: "\(out.balusters)")
                }
            }
        }
        .formStyle(.grouped)
    }

    private func update(_ name: String, _ body: (inout RailingSpec) -> Void) {
        var s = spec
        body(&s)
        env.document.perform(name) { tx in tx.setContent(entity.id, .parametric(.railing(s))) }
    }
}

/// Parameters of selected skirting boards.
struct SkirtingProperties: View {
    let env: ToolEnvironment
    let entity: Entity
    let spec: SkirtingSpec

    var body: some View {
        Form {
            TextField("Navn", text: Binding(get: { entity.name }, set: { new in env.document.perform("Rename") { tx in tx.setName(entity.id, new) } }))
            Section("Gulvlist") {
                LengthField("Høyde", value: spec.height) { v in update { $0.height = max(10, v) } }
                LengthField("Tykkelse", value: spec.thickness) { v in update { $0.thickness = max(5, v) } }
                TextField("Materiale", text: Binding(get: { spec.material }, set: { v in update { $0.material = v } }))
                LabeledContent("Lengde", value: String(format: "%.2f m", spec.length / 1000))
                LabeledContent("Stykker", value: "\(spec.runs.count)")
            }
        }
        .formStyle(.grouped)
    }

    private func update(_ body: (inout SkirtingSpec) -> Void) {
        var s = spec
        body(&s)
        env.document.perform("Skirting") { tx in tx.setContent(entity.id, .parametric(.skirting(s))) }
    }
}
