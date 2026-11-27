import BriscadCore
import BriscadModel
import BriscadParametric
import BriscadTools
import AppKit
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
            case .railing:
                Picker("Plassering", selection: $env.defaults.railingLocation) {
                    ForEach(RailingSpec.Location.allCases) { Text($0.title).tag($0) }
                }
                .frame(width: 220)
                Picker("Utfylling", selection: $env.defaults.railingInfill) {
                    ForEach(RailingSpec.Infill.allCases) { Text($0.title).tag($0) }
                }
                .frame(width: 170)
                OptionLength("Høyde", value: env.defaults.railingHeight) { env.defaults.railingHeight = max(300, $0) }
            case .cabinet:
                Picker("Type", selection: $env.defaults.cabinetKind) {
                    ForEach(CabinetSpec.Kind.allCases) { Text($0.title).tag($0) }
                }
                .frame(width: 170)
                OptionLength("Bredde", value: env.defaults.cabinetWidth) { env.defaults.cabinetWidth = max(150, $0) }
                presets(["300": (300, 0), "400": (400, 0), "500": (500, 0), "600": (600, 0), "800": (800, 0), "900": (900, 0), "1000": (1000, 0), "1200": (1200, 0)]) { w, _ in
                    env.defaults.cabinetWidth = w
                }
            case .eyeLevel:
                OptionLength("Personhøyde", value: env.defaults.personHeight) { env.defaults.personHeight = max(500, $0) }
                Text("øye \(LengthFormatter.string(max(200, env.defaults.personHeight - 120)))").foregroundStyle(.secondary)
            case .sketch:
                Picker("Vegg", selection: $env.defaults.wallType) {
                    ForEach(WallType.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .frame(width: 200)
                OptionLength("Tykkelse", value: env.defaults.wallThickness) { env.defaults.wallThickness = max(10, $0) }
                OptionLength("Høyde", value: env.defaults.wallHeight) { env.defaults.wallHeight = max(10, $0) }
                Toggle("Vegger følger skissen", isOn: $env.defaults.sketchAutoWalls)
            case .paint:
                MaterialMenu(selection: env.defaults.paintMaterial, custom: env.model.settings.customMaterials) { env.defaults.paintMaterial = $0 }
                Button("Importer tekstur…") { TextureImporter.run(env) }
                    .help("Bilde eller nedlastet skannmappe (Quixel Megascans/Fab, Poly Haven, ambientCG): fargekartet legges i dokumentet.")
                Text("Farge").foregroundStyle(.secondary)
                ForEach(Array(palette.enumerated()), id: \.offset) { _, c in
                    Button { env.defaults.paintColor = c } label: {
                        Circle().fill(Color(red: Double(c.x), green: Double(c.y), blue: Double(c.z))).frame(width: 16, height: 16)
                            .overlay(Circle().stroke(env.defaults.paintColor == c ? Color.accentColor : .clear, lineWidth: 2))
                    }
                    .buttonStyle(.plain)
                }
                ColorPicker("Egen", selection: Binding(
                    get: { Color(red: Double(env.defaults.paintColor.x), green: Double(env.defaults.paintColor.y), blue: Double(env.defaults.paintColor.z)) },
                    set: { c in
                        let ns = NSColor(c).usingColorSpace(.sRGB) ?? .gray
                        env.defaults.paintColor = SIMD4(Float(ns.redComponent), Float(ns.greenComponent), Float(ns.blueComponent), 1)
                    }
                ))
                .labelsHidden()
            case .tape:
                Toggle("Lag målsetting", isOn: $env.defaults.tapeCreatesDimension)
                OptionLength("Avstand fra målt linje", value: env.defaults.dimensionOffset) { env.defaults.dimensionOffset = $0 }
            default:
                Text(env.activeToolID.title).foregroundStyle(.secondary)
            }
            if env.interiorView {
                Divider().frame(height: 16)
                Text("Snitt").foregroundStyle(.secondary)
                Slider(value: Binding(get: { env.interiorCutHeight }, set: { env.interiorCutHeight = $0 }), in: 200...3000, step: 50)
                    .frame(width: 120)
                Text(LengthFormatter.string(env.interiorCutHeight)).monospacedDigit().frame(width: 70, alignment: .leading)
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

private let palette: [SIMD4<Float>] = [
    SIMD4(0.95, 0.95, 0.93, 1), SIMD4(0.85, 0.80, 0.70, 1), SIMD4(0.72, 0.55, 0.38, 1), SIMD4(0.45, 0.32, 0.22, 1),
    SIMD4(0.80, 0.82, 0.85, 1), SIMD4(0.35, 0.37, 0.40, 1), SIMD4(0.60, 0.72, 0.60, 1), SIMD4(0.55, 0.65, 0.80, 1),
    SIMD4(0.85, 0.45, 0.40, 1), SIMD4(0.92, 0.78, 0.40, 1),
]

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


/// Menu of the built-in materials with a colour swatch each; nil means "paint a colour".
struct MaterialMenu: View {
    let selection: String?
    var custom: [BriscadCore.Material] = []
    let onSelect: (String?) -> Void

    var body: some View {
        Menu {
            Button("Bare farge (ingen tekstur)") { onSelect(nil) }
            Divider()
            if !custom.isEmpty {
                Section("Importerte teksturer") {
                    ForEach(custom) { m in
                        Button { onSelect(m.id) } label: { Label { Text(m.name) } icon: { swatch(m) } }
                    }
                }
            }
            Section("Bibliotek") {
                ForEach(MaterialLibrary.builtIn) { m in
                    Button { onSelect(m.id) } label: {
                        Label { Text(m.name) } icon: { swatch(m) }
                    }
                }
            }
        } label: {
            HStack(spacing: 6) {
                if let m = custom.first(where: { $0.id == selection }) ?? MaterialLibrary.material(selection) { swatch(m); Text(m.name) } else { Text("Materiale") }
            }
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("Materiale som påføres med maleverktøyet")
    }

    private func swatch(_ m: BriscadCore.Material) -> some View {
        RoundedRectangle(cornerRadius: 3)
            .fill(Color(red: Double(m.color.x), green: Double(m.color.y), blue: Double(m.color.z)))
            .frame(width: 14, height: 14)
            .overlay(RoundedRectangle(cornerRadius: 3).stroke(.secondary.opacity(0.5), lineWidth: 0.5))
    }
}
