import AppKit
import BriscadModel
import BriscadQuantities
import BriscadTools
import SwiftUI
import UniformTypeIdentifiers

/// Bill of materials and nesting for the whole model, exportable as CSV.
struct QuantitiesPane: View {
    let env: ToolEnvironment

    var body: some View {
        let summary = ModelQuantities.summary(for: env.model)
        let parts = summary.bill.mergedParts
        let items = summary.bill.mergedItems
        let sources = Array(Set(parts.map(\.source) + items.map(\.source))).sorted()
        Form {
            if parts.isEmpty && items.isEmpty {
                Text("Tegn vegger eller trapper for å få kappliste.").foregroundStyle(.secondary)
            } else {
                Section {
                    Button("Eksporter kappliste (CSV)…") { export(summary.bill.csv()) }
                    LabeledContent("Deler", value: "\(parts.reduce(0) { $0 + $1.quantity }) stk i \(parts.count) linjer")
                }
                if !summary.linear.isEmpty {
                    Section("Lengder (kapp fra standardlengder)") {
                        ForEach(summary.linear, id: \.material) { r in
                            LabeledContent(r.material) {
                                Text("\(r.stocks.count) lengder, \(String(format: "%.1f", r.totalLength / 1000)) m, \(String(format: "%.0f %%", r.utilisation * 100)) utnyttelse")
                                    .font(.caption).multilineTextAlignment(.trailing)
                            }
                        }
                    }
                }
                if !summary.sheets.isEmpty {
                    Section("Plater") {
                        ForEach(summary.sheets, id: \.material) { r in
                            LabeledContent(r.material) {
                                Text("\(r.sheets.count) plater, \(String(format: "%.0f %%", r.utilisation * 100)) utnyttelse")
                                    .font(.caption)
                            }
                        }
                    }
                }
                ForEach(sources, id: \.self) { source in
                    let mine = parts.filter { $0.source == source }
                    let myItems = items.filter { $0.source == source }
                    Section(source) {
                        ForEach(mine) { p in
                            VStack(alignment: .leading, spacing: 1) {
                                HStack {
                                    Text(p.name)
                                    Spacer()
                                    Text("\(p.quantity) stk").monospacedDigit()
                                }
                                Text("\(p.material) · \(p.dimensionString)\(p.notes.isEmpty ? "" : " · \(p.notes)")")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        ForEach(myItems) { i in
                            HStack {
                                Text(i.name).foregroundStyle(.secondary)
                                Spacer()
                                Text("\(String(format: i.quantity == i.quantity.rounded() ? "%.0f" : "%.1f", i.quantity)) \(i.unit)").monospacedDigit()
                            }
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private func export(_ csv: String) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.nameFieldStringValue = "kappliste.csv"
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            try? csv.data(using: .utf8)?.write(to: url)
        }
    }
}
