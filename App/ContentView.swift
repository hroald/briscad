import BriscadRender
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
        if let v = environment["BRISCAD_SYSTEMCOLORS"] { env.showSystemColors = v != "0" }
        if let v = environment["BRISCAD_FURNITURE"] { env.setFurnishing(v != "0") }
        if environment["BRISCAD_PHOTO"] == "1" { env.showPhotoRender = true }   // screenshots of the render window
        // BRISCAD_SELECT="<entity name>" [BRISCAD_PART=<index>] selects an object (and one of its
        // pieces) for scripted screenshots of the inspector.
        if let name = environment["BRISCAD_SELECT"], let e = document.document.model.allEntities.first(where: { $0.name == name }) {
            env.selection = [.entity(e.id)]
            if let p = environment["BRISCAD_PART"].flatMap(Int.init) { env.selectedPart = (e.id, p) }
            SelectTool.drawSelection(env)
        }
        if let v = environment["BRISCAD_STYLE"], let m = RenderStyle.Mode(rawValue: v) { env.style.mode = m }
        if environment["BRISCAD_SHADOWS"] == "1" { env.style.shadows = true }
        // BRISCAD_CAMERA="ex,ey,ez,tx,ty,tz" stands the camera at a point looking at a target.
        if let v = environment["BRISCAD_CAMERA"] {
            let n = v.split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
            if n.count == 6 {
                var cam = Camera()
                cam.standAt(eye: Vec3(n[0], n[1], n[2]), towards: Vec3(n[3], n[4], n[5]))
                let dz = n[5] - n[2], dh = (Vec2(n[3] - n[0], n[4] - n[1])).length
                cam.pitch = -atan2(dz, max(dh, 1))
                cam.target = Vec3(n[0], n[1], n[2]) - cam.eyeDirection * cam.distance
                cam.eyeLevel = false        // a placed view, not the person tool: scrolling zooms
                env.pendingCamera = cam
                env.interiorView = false
            }
        }
        if let v = environment["BRISCAD_INTERIOR"] { env.interiorView = v != "0" }   // wins over the camera hook
        if let v = environment["BRISCAD_LEVEL"], let i = Int(v) {
            let levels = document.document.model.settings.sortedLevels
            if levels.indices.contains(i) { env.activeLevelID = levels[i].id }
        }
        _env = State(initialValue: env)
    }

    private var doc: BriscadModel.Document { document.document }
    @State private var analysisCache = AnalysisCache()

    var body: some View {
        // Room detection and rule evaluation take hundreds of milliseconds on a real house;
        // only redo them when the model changed, never per mouse move or orbit step.
        let analysis = analysisCache.analysis(for: doc.model, generation: doc.generation)
        HSplitView {
            HStack(spacing: 0) {
                SideToolbar(env: env, editor: editor)
                Divider()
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
                    clipZ: env.clipZ,
                    textures: env.showTextures,
                    showGlass: env.showGlass,
                    showDoors: env.showDoors,
                    systemColors: env.showSystemColors,
                    renderMode: env.style.mode,
                    shadows: env.style.shadows,
                    sectionPlane: env.sectionPlane
                )
                .overlay { RoomLabelsOverlay(env: env, rooms: analysis.rooms, results: analysis.results) }
                .overlay(alignment: .topLeading) { RuleBadgeLayer(env: env, results: analysis.results) }
                .overlay(alignment: .topTrailing) { ViewCube(env: env, aspect: env.viewportSize.x / max(1, env.viewportSize.y)).padding(10) }
                .frame(minWidth: 480, minHeight: 360)
                StatusBar(env: env, editor: editor)
                }
            }
            InspectorView(env: env, editor: editor, rooms: analysis.rooms, results: analysis.results)
                .frame(minWidth: 260, idealWidth: 320, maxWidth: 420)
        }
        .sheet(isPresented: $editor.showLevelsEditor) { LevelsEditor(env: env) }
        .sheet(isPresented: Binding(get: { env.showPhotoRender }, set: { env.showPhotoRender = $0 })) { PhotoRenderSheet(env: env) }
        .focusedSceneValue(\.toolEnvironment, env)
        .toolbar {
            ToolbarItemGroup(placement: .principal) {
                // Creation tools on top; navigation, measuring and editing live in the side bar.
                ForEach(ToolID.creationTools) { tool in
                    toolButton(tool)
                }
            }
            ToolbarItemGroup(placement: .primaryAction) {
                LevelPicker(env: env, editor: editor)
                ScenesMenu(env: env)
                Button { EditActions.addBox(to: env) } label: { Label("Legg til boks", systemImage: "plus.square") }
                    .help("Legg til en boks på 600 mm")
            }
        }
        .onAppear { doc.undoManager = undoManager }
        .onChange(of: undoManager == nil) { _, _ in doc.undoManager = undoManager }
    }

    private func toolButton(_ tool: ToolID) -> some View {
        Toggle(isOn: Binding(get: { env.activeToolID == tool }, set: { if $0 { env.setTool(tool) } })) {
            Label(tool.title, systemImage: ContentView.icon(for: tool))
        }
        .help(tool.help)
    }

    static func icon(for tool: ToolID) -> String {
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
        case .eyeLevel: "figure.stand"
        case .railing: "rectangle.split.3x1.fill"
        case .sectionPlane: "scissors"
        case .circle: "circle"
        case .arc: "point.topleft.down.to.point.bottomright.curvepath"
        case .polygon: "hexagon"
        case .offset: "square.on.square.dashed"
        case .followMe: "point.bottomleft.forward.to.point.topright.scurvepath"
        case .scale: "arrow.up.left.and.arrow.down.right"
        case .protractor: "angle"
        case .text: "textformat"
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


/// Navigation, measuring and editing tools plus the view toggles, down the left side.
private struct SideToolbar: View {
    let env: ToolEnvironment
    let editor: EditorState

    var body: some View {
        // Scrolls when the window is shorter than the strip, so the strip never forces the
        // window taller than the screen.
        ScrollView(.vertical, showsIndicators: false) {
        VStack(spacing: 6) {
            ForEach(ToolID.sidebarTools) { tool in
                sideButton(tool.title, icon: ContentView.icon(for: tool), help: tool.help, active: env.activeToolID == tool) { env.setTool(tool) }
            }
            Divider().padding(.vertical, 4)
            sideButton("Innvendig", icon: "house.lodge", help: "Innvendig: skjær bort alt over aktiv etasje så du ser inn i planen (⌘I).", active: env.interiorView) { env.interiorView.toggle() }
            sideButton("Romareal", icon: "textformat.size", help: "Vis romnavn og areal (⇧⌘R).", active: env.showRoomLabels) { env.showRoomLabels.toggle() }
            sideButton("Teksturer", icon: "paintpalette", help: "Vis materialteksturer (⇧⌘T); av gir flate farger.", active: env.showTextures) { env.showTextures.toggle() }
            sideButton("Glass", icon: "window.casement", help: "Vis glass i vinduer (⇧⌘G).", active: env.showGlass) { env.showGlass.toggle() }
            sideButton("Dører", icon: "door.left.hand.closed", help: "Vis dørblad (⇧⌘D).", active: env.showDoors) { env.showDoors.toggle() }
            sideButton("Anlegg", icon: "fan", help: "Fargekod ventilasjon etter system (⇧⌘V): uteluft grønn, tilluft blå, avtrekk gul, avkast brun, kjøkkenavtrekk lilla. I røntgen tegnes kanalene heldekkende.", active: env.showSystemColors) { env.showSystemColors.toggle() }
            sideButton("Møbler", icon: "sofa", help: "Vis møbler, tekstiler og lamper (⇧⌘M): alt på laget «Møblering».", active: env.showFurnishing) { env.setFurnishing(!env.showFurnishing) }
            sideButton("Fotorealistisk bilde", icon: "camera.aperture", help: "Fotorealistisk bilde fra kameraet du ser gjennom nå (⇧⌘F): Blender rendrer med sol og himmel.", active: env.showPhotoRender) { env.showPhotoRender = true }
            sideButton("Skygger", icon: "sun.max", help: "Skygger fra sola (⇧⌘S).", active: env.style.shadows) { env.style.shadows.toggle() }
            Menu {
                ForEach(RenderStyle.Mode.allCases) { m in
                    Button { env.style.mode = m } label: { if env.style.mode == m { Label(m.title, systemImage: "checkmark") } else { Text(m.title) } }
                }
                if env.sectionPlane != nil {
                    Divider()
                    Button("Fjern snittplan") { env.sectionPlane = nil }
                }
            } label: {
                Image(systemName: "cube.transparent").font(.system(size: 15)).frame(width: 32, height: 28).contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .frame(width: 32, height: 28)
            .help("Visningsstil: skyggelagt, skjulte linjer, trådmodell, røntgen, monokrom.")
            sideButton("Avvik", icon: "exclamationmark.triangle", help: "Vis avvik fra TEK17 og anbefalinger som merker i modellen (⇧⌘P).", active: env.showBadges) { env.showBadges.toggle() }
            Divider().padding(.vertical, 4)
            sideButton("Vis alt", icon: "arrow.up.left.and.arrow.down.right", help: "Vis hele modellen.", active: false) { editor.frameAllRequest += 1 }
            sideButton("Plan", icon: "square.grid.3x3.topleft.filled", help: "Planvisning ovenfra av aktiv etasje.", active: false) { editor.planViewRequest += 1 }
            sideButton("Perspektiv", icon: "perspective", help: "Perspektiv eller parallellprojeksjon.", active: editor.isPerspective) { editor.isPerspective.toggle() }
        }
        .padding(.vertical, 8)
        .frame(width: 44)
        }
        .frame(width: 44)
        .background(.bar)
    }

    private func sideButton(_ title: String, icon: String, help: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 15))
                .frame(width: 32, height: 28)
                .background(active ? Color.accentColor.opacity(0.9) : Color.clear, in: RoundedRectangle(cornerRadius: 6))
                .foregroundStyle(active ? Color.white : Color.primary)
                // The whole square takes the click, not just the symbol's drawn strokes.
                .contentShape(RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(title)
    }
}
