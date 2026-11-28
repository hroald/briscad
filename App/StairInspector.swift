import BriscadCore
import BriscadGeometry
import BriscadModel
import BriscadParametric
import BriscadTools
import SwiftUI

/// Parameters and solved geometry of a selected stair.
struct StairProperties: View {
    let env: ToolEnvironment
    let entity: Entity
    let spec: StairSpec

    var body: some View {
        let sol = spec.solve()
        Form {
            TextField("Navn", text: Binding(
                get: { entity.name },
                set: { new in env.document.perform("Rename") { tx in tx.setName(entity.id, new) } }
            ))
            Section("Trapp") {
                Picker("Type", selection: Binding(get: { spec.kind }, set: { k in update("Stair type") { $0.kind = k } })) {
                    ForEach(StairSpec.Kind.allCases) { Text($0.title).tag($0) }
                }
                if spec.kind == .spiral {
                    Toggle("Mot klokka", isOn: Binding(get: { spec.turnsLeft }, set: { v in update("Stair turn") { $0.turnsLeft = v } }))
                    LengthField("Søylediameter", value: spec.spiralCoreDiameter) { v in update("Column") { $0.spiralCoreDiameter = max(40, v) } }
                    LengthField("Ganglinje fra søyle", value: spec.walkingLineOffset) { v in update("Walking line") { $0.walkingLineOffset = max(100, v) } }
                }
                if spec.kind != .straight && spec.kind != .spiral {
                    Toggle("Svinger til venstre", isOn: Binding(get: { spec.turnsLeft }, set: { v in update("Stair turn") { $0.turnsLeft = v } }))
                    Stepper("Trinn i første løp: \(sol.flightSteps[0])", value: Binding(
                        get: { sol.flightSteps[0] },
                        set: { v in update("Stair flights") { $0.firstFlightSteps = v } }
                    ), in: 1...max(1, sol.flightSteps.reduce(0, +) - 1))
                }
                if spec.kind == .lShapedWinder || spec.kind == .uShapedWinder {
                    Stepper("Svingtrinn: \(spec.winderCount)", value: Binding(
                        get: { spec.winderCount },
                        set: { v in update("Winders") { $0.winderCount = max(3, v) } }
                    ), in: 3...20)
                    LengthField("Ganglinje fra innerkant", value: spec.walkingLineOffset) { v in update("Walking line") { $0.walkingLineOffset = max(0, v) } }
                }
                if spec.kind == .uShapedWinder {
                    LengthField("Åpning mellom løpene", value: spec.flightGap) { v in update("Flight gap") { $0.flightGap = max(0, v) } }
                }
                LengthField("Etasjehøyde", value: spec.totalRise) { v in update("Stair rise") { $0.totalRise = max(200, v) } }
                LengthField("Fri bredde", value: spec.width) { v in update("Stair width") { $0.width = max(300, v) } }
                Stepper("Opptrinn: \(sol.risers)", value: Binding(get: { sol.risers }, set: { v in update("Risers") { $0.riserCount = v } }), in: 2...40)
                LengthField("Inntrinn", value: sol.going) { v in update("Going") { $0.going = max(150, v) } }
                Button("Løs automatisk") { update("Solve stair") { $0.riserCount = nil; $0.going = nil } }
            }
            Section("Beregnet") {
                row("Opptrinn", String(format: "%.1f mm", sol.riserHeight), ok: sol.riserHeight <= 190)
                row("Inntrinn", String(format: "%.0f mm", sol.going), ok: sol.going >= 250)
                row("2 × opptrinn + inntrinn", String(format: "%.0f mm", sol.formula), ok: sol.formula >= 620 && sol.formula <= 640)
                row("Stigningsvinkel", String(format: "%.1f°", sol.angleDegrees), ok: sol.angleDegrees >= 30 && sol.angleDegrees <= 36)
                row("Løp", sol.flightSteps.map { "\($0) trinn" }.joined(separator: " + repos + "), ok: true)
            }
            Section("Rekkverk og detaljer") {
                Toggle("Håndløper venstre", isOn: Binding(get: { spec.handrailLeft }, set: { v in update("Handrail") { $0.handrailLeft = v } }))
                Toggle("Håndløper høyre", isOn: Binding(get: { spec.handrailRight }, set: { v in update("Handrail") { $0.handrailRight = v } }))
                LengthField("Håndløperhøyde", value: spec.handrailHeight) { v in update("Handrail height") { $0.handrailHeight = v } }
                Picker("Vanger", selection: Binding(get: { spec.stringerStyle }, set: { v in update("Stringers") { $0.stringerStyle = v } })) {
                    ForEach(StairSpec.StringerStyle.allCases) { Text($0.title).tag($0) }
                }
                Toggle("Tette opptrinn", isOn: Binding(get: { spec.closedRisers }, set: { v in update("Risers") { $0.closedRisers = v } }))
                LengthField("Trinntykkelse", value: spec.treadThickness) { v in update("Tread") { $0.treadThickness = max(10, v) } }
                LengthField("Trinnnese", value: spec.nosing) { v in update("Nosing") { $0.nosing = max(0, v) } }
                Toggle("Spilevegg fra gulv (vertikale spiler)", isOn: Binding(get: { spec.slatScreen }, set: { v in update("Slats") { $0.slatScreen = v } }))
                Toggle("Glass under håndløper", isOn: Binding(get: { spec.glassBalustrade }, set: { v in update("Glass") { $0.glassBalustrade = v } }))
                Toggle("Spiler under håndløper", isOn: Binding(get: { spec.balusters }, set: { v in update("Balusters") { $0.balusters = v } }))
                if spec.balusters {
                    LengthField("Spilebredde", value: spec.balusterWidth) { v in update("Balusters") { $0.balusterWidth = max(10, v) } }
                    LengthField("Åpning mellom spiler", value: spec.balusterGap) { v in update("Balusters") { $0.balusterGap = max(10, v) } }
                }
                Toggle("Vegg på venstre side (håndløper på vegg)", isOn: Binding(get: { spec.wallLeft }, set: { v in update("Wall side") { $0.wallLeft = v } }))
                Toggle("Vegg på høyre side (håndløper på vegg)", isOn: Binding(get: { spec.wallRight }, set: { v in update("Wall side") { $0.wallRight = v } }))
                Button("Finn vegger og innredning langs trappen") {
                    var s = spec
                    s.guards = StairGuards.guards(for: entity.id, in: env.model)
                    env.document.perform("Stair guards") { tx in tx.setContent(entity.id, .parametric(.stair(s))) }
                }
                .help("Ingen spiler eller stolper der vegger, hyller eller høyskap allerede sikrer siden (\(spec.guards.count) funnet)")
                Toggle("Hovedstolper 90 × 90", isOn: Binding(get: { spec.newelPosts }, set: { v in update("Newel posts") { $0.newelPosts = v } }))
            }
            Section("Fri høyde") {
                Toggle("Vis frihøydevolum", isOn: Binding(get: { spec.showHeadroom }, set: { v in update("Headroom") { $0.showHeadroom = v } }))
                LengthField("Krav til fri høyde", value: spec.headroomClearance) { v in update("Headroom") { $0.headroomClearance = max(1500, v) } }
                if let h = headroom {
                    row("Målt fri høyde", h > 50_000 ? "fritt" : String(format: "%.0f mm", h), ok: h >= spec.headroomClearance)
                }
            }
        }
        .formStyle(.grouped)
    }

    /// Smallest vertical clearance above the treads to anything overhead.
    private var headroom: Double? {
        let model = env.model
        let out = StairGenerator.generate(spec)
        let world = model.worldTransform(of: entity.id)
        var best = Double.infinity
        for tread in out.treads {
            let c = tread.polygon.outer.reduce(Vec2.zero, +) / Double(max(1, tread.polygon.outer.count))
            let p = world.apply(toPoint: Vec3(c.x, c.y, tread.top + 5))
            let hit = model.pick(Ray(origin: p, direction: Vec3(0, 0, 1)), where: { $0.id != entity.id && $0.content.dimension == nil && $0.content.sketch == nil })
            best = min(best, hit.map { $0.t + 5 } ?? 99_999)
        }
        return best.isFinite ? best : nil
    }

    private func row(_ label: String, _ value: String, ok: Bool) -> some View {
        LabeledContent(label) {
            HStack(spacing: 4) {
                Text(value).monospacedDigit()
                Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(ok ? .green : .orange)
            }
        }
    }

    private func update(_ name: String, _ body: (inout StairSpec) -> Void) {
        var s = spec
        body(&s)
        env.document.perform(name) { tx in tx.setContent(entity.id, .parametric(.stair(s))) }
    }
}
