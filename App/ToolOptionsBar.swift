import BriscadCore
import BriscadModel
import BriscadParametric
import BriscadTools
import SwiftUI

/// Options for the active tool: wall type and size, door and window sizes.
struct ToolOptionsBar: View {
    @Bindable var env: ToolEnvironment

    var body: some View {
        HStack(spacing: 14) {
            switch env.activeToolID {
            case .wall:
                Picker("Type", selection: $env.defaults.wallType) {
                    ForEach(WallType.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .frame(width: 200)
                OptionLength("Tykkelse", value: env.defaults.wallThickness) { env.defaults.wallThickness = max(10, $0) }
                OptionLength("Høyde", value: env.defaults.wallHeight) { env.defaults.wallHeight = max(10, $0) }
                Picker("Justering", selection: $env.defaults.wallJustification) {
                    ForEach(WallSpec.Justification.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .frame(width: 160)
            case .door:
                OptionLength("Bredde", value: env.defaults.doorWidth) { env.defaults.doorWidth = max(300, $0) }
                OptionLength("Høyde", value: env.defaults.doorHeight) { env.defaults.doorHeight = max(300, $0) }
                Picker("Hengsel", selection: $env.defaults.doorHinge) {
                    ForEach(WallOpening.Hinge.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .frame(width: 150)
                Toggle("Slår mot venstre side", isOn: $env.defaults.doorOpensToLeft)
                presets(["M8×21": (800, 2100), "M9×21": (900, 2100), "M10×21": (1000, 2100), "Dobbel 15×21": (1500, 2100)]) { w, h in
                    env.defaults.doorWidth = w
                    env.defaults.doorHeight = h
                }
            case .window:
                OptionLength("Bredde", value: env.defaults.windowWidth) { env.defaults.windowWidth = max(200, $0) }
                OptionLength("Høyde", value: env.defaults.windowHeight) { env.defaults.windowHeight = max(200, $0) }
                OptionLength("Brystning", value: env.defaults.windowSill) { env.defaults.windowSill = max(0, $0) }
                presets(["6×6": (600, 600), "9×12": (900, 1200), "12×12": (1200, 1200), "15×13": (1500, 1300), "Rømning 10×12": (1000, 1200)]) { w, h in
                    env.defaults.windowWidth = w
                    env.defaults.windowHeight = h
                }
            case .stair:
                Picker("Type", selection: $env.defaults.stairKind) {
                    ForEach(StairSpec.Kind.allCases) { Text($0.title).tag($0) }
                }
                .frame(width: 180)
                Toggle("Svinger venstre", isOn: $env.defaults.stairTurnsLeft)
                OptionLength("Bredde", value: env.defaults.stairWidth) { env.defaults.stairWidth = max(300, $0) }
                Text("Høyde: \(LengthFormatter.string(env.activeLevelRise)) til neste etasje").foregroundStyle(.secondary)
            case .cabinet:
                Picker("Type", selection: $env.defaults.cabinetKind) {
                    ForEach(CabinetSpec.Kind.allCases) { Text($0.title).tag($0) }
                }
                .frame(width: 170)
                OptionLength("Bredde", value: env.defaults.cabinetWidth) { env.defaults.cabinetWidth = max(150, $0) }
                presets(["300": (300, 0), "400": (400, 0), "500": (500, 0), "600": (600, 0), "800": (800, 0), "900": (900, 0), "1000": (1000, 0), "1200": (1200, 0)]) { w, _ in
                    env.defaults.cabinetWidth = w
                }
            default:
                Text(env.activeToolID.title).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .controlSize(.small)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(.bar)
    }

    private func presets(_ items: KeyValuePairs<String, (Double, Double)>, apply: @escaping (Double, Double) -> Void) -> some View {
        Menu("Standardmål") {
            ForEach(Array(items), id: \.key) { item in
                Button(item.key) { apply(item.value.0, item.value.1) }
            }
        }
        .frame(width: 130)
    }
}

/// Compact labelled length field for option bars.
struct OptionLength: View {
    let label: String
    let value: Double
    let onCommit: (Double) -> Void

    init(_ label: String, value: Double, onCommit: @escaping (Double) -> Void) {
        self.label = label
        self.value = value
        self.onCommit = onCommit
    }

    var body: some View {
        HStack(spacing: 4) {
            Text(label).foregroundStyle(.secondary)
            LengthField("", value: value, onCommit: onCommit)
                .textFieldStyle(.roundedBorder)
                .frame(width: 90)
        }
    }
}
