import BriscadCore
import BriscadGeometry
import BriscadModel
import SwiftUI

struct ContentView: View {
    let document: BriscadDocument
    @State private var editor = EditorState()
    @Environment(\.undoManager) private var undoManager

    private var doc: Document { document.document }

    var body: some View {
        HSplitView {
            ViewportView(
                model: doc.model,
                generation: doc.generation,
                selection: editor.selection,
                hover: editor.hover,
                isPerspective: editor.isPerspective,
                frameAllRequest: editor.frameAllRequest,
                onPick: { hit, flags in
                    editor.select(hit?.entity, extend: flags.contains(.shift) || flags.contains(.command))
                },
                onHover: { editor.hover = $0 },
                onDelete: { EditActions.deleteSelection(in: doc, editor: editor) },
                onArrow: { EditActions.moveSelection(in: doc, editor: editor, by: $0) },
                onDoubleClickGround: { p in
                    EditActions.addBox(to: doc, editor: editor, at: Vec3(p.x - 300, p.y - 300, 0))
                }
            )
            .frame(minWidth: 480, minHeight: 360)
            InspectorView(document: doc, editor: editor)
                .frame(minWidth: 240, idealWidth: 280, maxWidth: 360)
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button { EditActions.addBox(to: doc, editor: editor) } label: {
                    Label("Add Box", systemImage: "plus.square")
                }
                .help("Add a 600 mm box")
                Button { EditActions.deleteSelection(in: doc, editor: editor) } label: {
                    Label("Delete", systemImage: "trash")
                }
                .disabled(editor.selection.isEmpty)
                .help("Delete selection")
                Divider()
                Button { editor.frameAllRequest += 1 } label: {
                    Label("Zoom Extents", systemImage: "arrow.up.left.and.arrow.down.right")
                }
                .help("Frame the whole model")
                Toggle(isOn: $editor.isPerspective) {
                    Label("Perspective", systemImage: "perspective")
                }
                .help("Toggle perspective / parallel projection")
            }
        }
        .onAppear { doc.undoManager = undoManager }
        .onChange(of: undoManager == nil) { _, _ in doc.undoManager = undoManager }
    }
}
