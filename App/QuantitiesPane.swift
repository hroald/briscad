import AppKit
import BriscadIO
import BriscadModel
import BriscadReports
import BriscadQuantities
import BriscadTools
import SwiftUI
import UniformTypeIdentifiers

/// Bill of materials and nesting for the whole model, exportable as CSV.
struct QuantitiesPane: View {
    let env: ToolEnvironment
    @State private var cache = SummaryCache()

    var body: some View {
        let summary = cache.summary(for: env.model, generation: env.document.generation)
        let parts = summary.bill.mergedParts
        let items = summary.bill.mergedItems
        let sources = Array(Set(parts.map(\.source) + items.map(\.source))).sorted()
        Form {
            if parts.isEmpty && items.isEmpty {
                Text("Tegn vegger eller trapper for å få kappliste.").foregroundStyle(.secondary)
            } else {
                Section {
                    Button("Eksporter kappliste (CSV)…") { export(summary.bill.csv()) }
                    Button("Eksporter mengder og kostnad (Excel)…") { exportXLSX() }
                    LabeledContent("Deler", value: "\(parts.reduce(0) { $0 + $1.quantity }) stk i \(parts.count) linjer")
                    let cost = CostEstimate.estimate(summary.bill, prices: env.model.settings.prices)
                    LabeledContent("Materialkostnad (veiledende)", value: String(format: "%.0f kr", cost.total))
                    if cost.unpriced > 0 { Text("\(cost.unpriced) linjer mangler pris.").font(.caption).foregroundStyle(.secondary) }
                }
                PriceListSection(env: env)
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

    private func exportXLSX() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "xlsx") ?? .data]
        panel.nameFieldStringValue = "mengder.xlsx"
        let model = env.model
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            try? XLSXWriter.write(Reports.quantitiesWorkbook(model: model), to: url)
        }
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


/// Nesting the whole model is slow enough that it should run once per model change.
@MainActor
final class SummaryCache {
    private var generation = Int.min
    private var cached: ModelQuantities.Summary?

    func summary(for model: Model, generation: Int) -> ModelQuantities.Summary {
        if let cached, generation == self.generation { return cached }
        let s = ModelQuantities.summary(for: model)
        cached = s
        self.generation = generation
        return s
    }
}


/// Editable unit prices used by the cost estimate.
private struct PriceListSection: View {
    let env: ToolEnvironment
    @State private var expanded = false

    var body: some View {
        Section {
            DisclosureGroup("Prisliste (\(env.model.settings.prices.count))", isExpanded: $expanded) {
                ForEach(env.model.settings.prices) { entry in
                    HStack {
                        TextField("", text: Binding(get: { entry.match }, set: { v in update(entry.id) { $0.match = v } }), prompt: Text("Materiale eller navn"))
                            .labelsHidden()
                        TextField("", value: Binding(get: { entry.price }, set: { v in update(entry.id) { $0.price = v } }), format: .number)
                            .labelsHidden()
                            .frame(width: 70).multilineTextAlignment(.trailing)
                        Text("kr").foregroundStyle(.secondary)
                        Button { env.document.perform("Price") { tx in tx.modifySettings { $0.prices.removeAll { $0.id == entry.id } } } } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.borderless)
                    }
                }
                Button("Legg til pris") { env.document.perform("Price") { tx in tx.modifySettings { $0.prices.append(PriceEntry(match: "", price: 0)) } } }
                Text("Pris per meter for lister og virke, per m² for plater, per enhet for varer. Første tekst som finnes i materialet eller navnet gjelder.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func update(_ id: UUID, _ body: @escaping (inout PriceEntry) -> Void) {
        env.document.perform("Price") { tx in
            tx.modifySettings { s in if let i = s.prices.firstIndex(where: { $0.id == id }) { body(&s.prices[i]) } }
        }
    }
}
