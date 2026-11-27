import BriscadCore
import BriscadGeometry
import BriscadModel
import Foundation
import BriscadParametric
import BriscadRules
import BriscadTools
import SwiftUI

struct ContentView: View {
    let document: BriscadDocument
    @State private var env: ToolEnvironment
    @State private var editor = EditorState()
    @Environment(\.undoManager) private var undoManager

    init(document: BriscadDocument) {
        self.document = document
        let env = ToolEnvironment(document: document.document)
        // Test hooks: BRISCAD_INTERIOR=0/1, BRISCAD_LEVEL=<index> for scripted screenshots.
        let environment = ProcessInfo.processInfo.environment
        if let v = environment["BRISCAD_INTERIOR"] { env.interiorView = v != "0" }
        if let v = environment["BRISCAD_LABELS"] { env.showRoomLabels = v != "0" }
        if let v = environment["BRISCAD_LEVEL"], let i = Int(v) {
            let levels = document.document.model.settings.sortedLevels
            if levels.indices.contains(i) { env.activeLevelID = levels[i].id }
        }
        _env = State(initialValue: env)
    }

    private var doc: Document { document.document }
    @State private var analysisCache = AnalysisCache()

    var body: some View {
        // Room detection and rule evaluation take hundreds of milliseconds on a real house;
        // only redo them when the model changed, never per mouse move or orbit step.
        let analysis = analysisCache.analysis(for: doc.model, generation: doc.generation)
        HSplitView {
            VStack(spacing: 0) {
                ToolOptionsBar(env: env)
                ViewportView(
                    env: env,
                    editor: editor,
                    model: doc.model,
                    generation: doc.generation,
                    selectedEntities: env.selection.entities,
                    overlay: env.overlay,
                    isPerspective: editor.isPerspective,
                    frameAllRequest: editor.frameAllRequest,
                    planViewRequest: editor.planViewRequest,
                    clipZ: env.clipZ
                )
                .overlay { RoomLabelsOverlay(env: env, rooms: analysis.rooms, results: analysis.results) }
                .frame(minWidth: 480, minHeight: 360)
                StatusBar(env: env, editor: editor)
            }
            InspectorView(env: env, editor: editor, rooms: analysis.rooms, results: analysis.results)
                .frame(minWidth: 260, idealWidth: 320, maxWidth: 420)
        }
        .sheet(isPresented: $editor.showLevelsEditor) { LevelsEditor(env: env) }
        .focusedSceneValue(\.toolEnvironment, env)
        .toolbar {
            ToolbarItemGroup(placement: .principal) {
                let selection = Binding(get: { env.activeToolID }, set: { env.setTool($0) })
                Picker("Tool", selection: selection) {
                    ForEach(ToolID.allCases.filter { !$0.isArchitectural }) { tool in
                        Label(tool.title, systemImage: icon(for: tool)).tag(tool)
                    }
                }
                .pickerStyle(.segmented)
                .help("Mellomrom velg, O roter visning, L linje, R rektangel, P trykk/trekk, M flytt, X roter, E visk ut, B mal, Q målebånd")
                Picker("Build", selection: selection) {
                    ForEach(ToolID.allCases.filter { $0.isArchitectural }) { tool in
                        Label(tool.title, systemImage: icon(for: tool)).tag(tool)
                    }
                }
                .pickerStyle(.segmented)
                .help("W vegg, D dør, V vindu, T trapp, K skap, S skisse, C kalibrer")
            }
            ToolbarItemGroup(placement: .primaryAction) {
                LevelPicker(env: env, editor: editor)
                ScenesMenu(env: env)
                Toggle(isOn: Binding(get: { env.interiorView }, set: { env.interiorView = $0 })) {
                    Label("Innvendig", systemImage: "house.lodge")
                }
                .help("Innvendig: skjær bort alt over aktiv etasje så du ser inn i planen. Utvendig: vis alt.")
                Toggle(isOn: Binding(get: { env.showRoomLabels }, set: { env.showRoomLabels = $0 })) {
                    Label("Romareal", systemImage: "textformat.size")
                }
                .help("Vis eller skjul romnavn og areal i 3D-visningen")
                Button { EditActions.addBox(to: env) } label: { Label("Legg til boks", systemImage: "plus.square") }
                    .help("Legg til en boks på 600 mm")
                Button { editor.frameAllRequest += 1 } label: {
                    Label("Vis alt", systemImage: "arrow.up.left.and.arrow.down.right")
                }
                .help("Vis hele modellen")
                Button { editor.planViewRequest += 1 } label: { Label("Plan", systemImage: "square.grid.3x3.topleft.filled") }
                    .help("Planvisning ovenfra av aktiv etasje")
                Toggle(isOn: $editor.isPerspective) { Label("Perspektiv", systemImage: "perspective") }
                    .help("Perspektiv eller parallellprojeksjon")
            }
        }
        .onAppear { doc.undoManager = undoManager }
        .onChange(of: undoManager == nil) { _, _ in doc.undoManager = undoManager }
    }

    private func icon(for tool: ToolID) -> String {
        switch tool {
        case .select: "cursorarrow"
        case .orbit: "rotate.3d"
        case .line: "line.diagonal"
        case .rectangle: "rectangle"
        case .pushPull: "square.3.layers.3d.down.right"
        case .move: "arrow.up.and.down.and.arrow.left.and.right"
        case .rotate: "arrow.trianglehead.2.clockwise.rotate.90"
        case .eraser: "eraser"
        case .paint: "paintbrush"
        case .tape: "ruler"
        case .wall: "rectangle.split.3x1"
        case .door: "door.left.hand.open"
        case .window: "window.horizontal"
        case .stair: "stairs"
        case .cabinet: "cabinet"
        case .calibrate: "scope"
        case .sketch: "pencil.and.ruler"
        }
    }
}

/// Status text on the left, value control box on the right (SketchUp's "VCB").
private struct StatusBar: View {
    let env: ToolEnvironment
    let editor: EditorState

    var body: some View {
        HStack(spacing: 12) {
            Text(env.status)
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer()
            Text(env.valueHint)
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
            Text(editor.vcbText.isEmpty ? "Skriv inn verdi" : editor.vcbText)
                .font(.callout.monospacedDigit())
                .foregroundStyle(editor.vcbText.isEmpty ? .tertiary : .primary)
                .frame(minWidth: 120, alignment: .trailing)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(RoundedRectangle(cornerRadius: 5).fill(.quaternary))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(.bar)
    }
}


/// Memoises `FactsBuilder.evaluate` per document generation.
@MainActor
final class AnalysisCache {
    private var generation = Int.min
    private var cached: (rooms: [DetectedRoom], results: [RuleResult]) = ([], [])

    func analysis(for model: Model, generation: Int) -> (rooms: [DetectedRoom], results: [RuleResult]) {
        if generation != self.generation {
            cached = FactsBuilder.evaluate(model)
            self.generation = generation
        }
        return cached
    }
}
