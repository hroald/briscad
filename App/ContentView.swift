import BriscadCore
import BriscadGeometry
import BriscadModel
import BriscadParametric
import BriscadTools
import SwiftUI

struct ContentView: View {
    let document: BriscadDocument
    @State private var env: ToolEnvironment
    @State private var editor = EditorState()
    @Environment(\.undoManager) private var undoManager

    init(document: BriscadDocument) {
        self.document = document
        _env = State(initialValue: ToolEnvironment(document: document.document))
    }

    private var doc: Document { document.document }

    var body: some View {
        let rooms = doc.model.detectRooms()
        HSplitView {
            VStack(spacing: 0) {
                ViewportView(
                    env: env,
                    editor: editor,
                    model: doc.model,
                    generation: doc.generation,
                    selectedEntities: env.selection.entities,
                    overlay: env.overlay,
                    isPerspective: editor.isPerspective,
                    frameAllRequest: editor.frameAllRequest
                )
                .overlay { RoomLabelsOverlay(env: env, rooms: rooms) }
                .frame(minWidth: 480, minHeight: 360)
                StatusBar(env: env, editor: editor)
            }
            InspectorView(env: env, rooms: rooms)
                .frame(minWidth: 240, idealWidth: 300, maxWidth: 380)
        }
        .toolbar {
            ToolbarItemGroup(placement: .principal) {
                let selection = Binding(get: { env.activeToolID }, set: { env.setTool($0) })
                Picker("Tool", selection: selection) {
                    ForEach(ToolID.allCases.filter { !$0.isArchitectural }) { tool in
                        Label(tool.title, systemImage: icon(for: tool)).tag(tool)
                    }
                }
                .pickerStyle(.segmented)
                .help("Space select, L line, R rectangle, P push/pull, M move, E eraser")
                Picker("Build", selection: selection) {
                    ForEach(ToolID.allCases.filter { $0.isArchitectural }) { tool in
                        Label(tool.title, systemImage: icon(for: tool)).tag(tool)
                    }
                }
                .pickerStyle(.segmented)
                .help("W wall, D door, V window")
            }
            ToolbarItemGroup(placement: .primaryAction) {
                Button { EditActions.addBox(to: env) } label: { Label("Add Box", systemImage: "plus.square") }
                    .help("Add a 600 mm box")
                Button { editor.frameAllRequest += 1 } label: {
                    Label("Zoom Extents", systemImage: "arrow.up.left.and.arrow.down.right")
                }
                .help("Frame the whole model")
                Toggle(isOn: $editor.isPerspective) { Label("Perspective", systemImage: "perspective") }
                    .help("Toggle perspective / parallel projection")
            }
        }
        .onAppear { doc.undoManager = undoManager }
        .onChange(of: undoManager == nil) { _, _ in doc.undoManager = undoManager }
    }

    private func icon(for tool: ToolID) -> String {
        switch tool {
        case .select: "cursorarrow"
        case .line: "line.diagonal"
        case .rectangle: "rectangle"
        case .pushPull: "square.3.layers.3d.down.right"
        case .move: "arrow.up.and.down.and.arrow.left.and.right"
        case .eraser: "eraser"
        case .wall: "rectangle.split.3x1"
        case .door: "door.left.hand.open"
        case .window: "window.horizontal"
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
            Text(editor.vcbText.isEmpty ? "Type a value" : editor.vcbText)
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
