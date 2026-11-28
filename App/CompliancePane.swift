import BriscadGeometry
import BriscadModel
import BriscadRules
import BriscadTools
import SwiftUI

/// TEK17 results for the whole model.
struct CompliancePane: View {
    let env: ToolEnvironment
    let results: [RuleResult]

    /// Breaches of requirements, and failed recommendations (warnings, not errors).
    private var fails: [RuleResult] { results.filter { $0.status == .fail && $0.rule.severity != .anbefaling } }
    private var warnings: [RuleResult] { results.filter { $0.status == .fail && $0.rule.severity == .anbefaling } }
    private var passes: [RuleResult] { results.filter { $0.status == .pass } }
    private var infos: [RuleResult] { results.filter { $0.status == .info || $0.status == .error } }

    var body: some View {
        Form {
            Section {
                Toggle("Tilgjengelig boenhet (TEK17 § 12-2)", isOn: Binding(
                    get: { env.model.settings.compliance.tilgjengeligBoenhet },
                    set: { v in env.document.perform("Compliance") { tx in tx.modifySettings { $0.compliance.tilgjengeligBoenhet = v } } }
                ))
                Picker("Regelsett", selection: Binding(
                    get: { env.model.settings.compliance.ruleSet },
                    set: { v in env.document.perform("Rule set") { tx in tx.modifySettings { $0.compliance.ruleSet = v } } }
                )) {
                    ForEach(RuleSet.available, id: \.id) { set in Text("\(set.name) (\(set.version))").tag(set.id) }
                }
                if let set = try? RuleSet.bundled(env.model.settings.compliance.ruleSet), let from = set.validFrom {
                    LabeledContent("Gjelder fra", value: from)
                }
                Text("Tallene i regelsettet er foreløpige og må kontrolleres mot gjeldende TEK17 og veiledning fra DiBK før bruk i søknad.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if !warnings.isEmpty {
                Section("Anbefalinger ikke fulgt (\(warnings.count))") {
                    ForEach(warnings) { r in
                        ResultRow(result: r)
                            .contentShape(Rectangle())
                            .background(env.focusedResultID == r.id ? Color.accentColor.opacity(0.15) : .clear)
                            .onTapGesture { focus(r) }
                    }
                }
            }
            if results.isEmpty {
                Section { Text("Tegn vegger og sett romtype under Rom for å få kontroll.").foregroundStyle(.secondary) }
            }
            if !fails.isEmpty {
                Section("Avvik (\(fails.count))") {
                    ForEach(fails) { r in
                        ResultRow(result: r)
                            .contentShape(Rectangle())
                            .background(env.focusedResultID == r.id ? Color.accentColor.opacity(0.15) : .clear)
                            .onTapGesture { focus(r) }
                    }
                }
            }
            if !infos.isEmpty {
                Section("Informasjon (\(infos.count))") { ForEach(infos) { ResultRow(result: $0) } }
            }
            if !passes.isEmpty {
                Section("Oppfylt (\(passes.count))") { ForEach(passes) { ResultRow(result: $0) } }
            }
        }
        .formStyle(.grouped)
    }

    /// Highlights the result's badge and turns the camera towards it.
    private func focus(_ r: RuleResult) {
        env.focusedResultID = r.id
        env.showBadges = true
        guard let anchor = r.anchor else { return }
        // The storey the object stands on (not where its badge floats).
        let floor = r.floorZ ?? (anchor.z - 1300)
        let levels = env.model.settings.sortedLevels
        if let level = levels.last(where: { $0.elevation <= floor + 50 }) ?? levels.first { env.activeLevelID = level.id }
        env.interiorView = true
        var cam = env.camera
        cam.target = anchor - Vec3(0, 0, 1000)
        cam.distance = min(cam.distance, 9000)
        env.pendingCamera = cam
    }
}

private struct ResultRow: View {
    let result: RuleResult

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: icon).foregroundStyle(color)
                Text(result.rule.title).fontWeight(.medium)
                Spacer()
                Text(result.subjectName).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            if result.status != .pass {
                Text(result.message).font(.caption)
            }
            HStack {
                Text("\(result.rule.source) · \(result.rule.severity.title)").font(.caption2).foregroundStyle(.tertiary)
                if let ref = result.rule.reference, let url = URL(string: ref) {
                    Link("DiBK", destination: url).font(.caption2)
                }
            }
        }
        .padding(.vertical, 2)
    }

    private var icon: String {
        switch result.status {
        case .pass: "checkmark.circle.fill"
        case .fail: result.rule.severity == .anbefaling ? "exclamationmark.triangle.fill" : "xmark.octagon.fill"
        case .info: "info.circle"
        case .error: "exclamationmark.triangle"
        }
    }

    private var color: Color {
        switch result.status {
        case .pass: .green
        case .fail: result.rule.severity == .anbefaling ? .yellow : .red
        case .info: .blue
        case .error: .orange
        }
    }
}
