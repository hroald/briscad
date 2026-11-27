import BriscadCore
import BriscadGeometry
import BriscadModel
import SwiftUI

struct InspectorView: View {
    let document: Document
    @Bindable var editor: EditorState

    var body: some View {
        VStack(spacing: 0) {
            OutlineList(document: document, editor: editor)
            Divider()
            PropertiesPane(document: document, editor: editor)
                .frame(maxHeight: 320)
        }
    }
}

private struct OutlineList: View {
    let document: Document
    @Bindable var editor: EditorState

    private struct Row: Identifiable {
        let entity: Entity
        let depth: Int
        var id: EntityID { entity.id }
    }

    private var rows: [Row] {
        var out: [Row] = []
        func visit(_ id: EntityID, depth: Int) {
            for e in document.model.children(of: id) {
                out.append(Row(entity: e, depth: depth))
                visit(e.id, depth: depth + 1)
            }
        }
        visit(document.model.rootID, depth: 0)
        return out
    }

    var body: some View {
        List(rows, selection: $editor.selection) { row in
            HStack(spacing: 6) {
                Image(systemName: row.entity.content.isGroup ? "folder" : "cube")
                    .foregroundStyle(.secondary)
                Text(row.entity.name)
            }
            .padding(.leading, CGFloat(row.depth) * 14)
        }
        .listStyle(.sidebar)
        .overlay {
            if rows.isEmpty {
                ContentUnavailableView("Empty model", systemImage: "cube.transparent",
                                       description: Text("Add a box from the toolbar or double-click the ground."))
            }
        }
    }
}

private struct PropertiesPane: View {
    let document: Document
    @Bindable var editor: EditorState

    private var selected: Entity? {
        guard editor.selection.count == 1, let id = editor.selection.first else { return nil }
        return document.model[id]
    }

    var body: some View {
        Group {
            if let e = selected {
                Form {
                    TextField("Name", text: Binding(
                        get: { e.name },
                        set: { new in document.perform("Rename") { tx in tx.setName(e.id, new) } }
                    ))
                    Section("Position") {
                        LengthField("X", value: e.transform.translation.x) { v in setPosition(e, axis: 0, v) }
                        LengthField("Y", value: e.transform.translation.y) { v in setPosition(e, axis: 1, v) }
                        LengthField("Z", value: e.transform.translation.z) { v in setPosition(e, axis: 2, v) }
                    }
                    if case .box(let size) = e.content {
                        Section("Size") {
                            LengthField("Width", value: size.x) { v in setSize(e, size, axis: 0, v) }
                            LengthField("Depth", value: size.y) { v in setSize(e, size, axis: 1, v) }
                            LengthField("Height", value: size.z) { v in setSize(e, size, axis: 2, v) }
                        }
                    }
                }
                .formStyle(.grouped)
            } else if editor.selection.count > 1 {
                ContentUnavailableView("\(editor.selection.count) items selected", systemImage: "cube.fill")
            } else {
                ContentUnavailableView("Nothing selected", systemImage: "cursorarrow",
                                       description: Text("Click an object in the viewport."))
            }
        }
    }

    private func setPosition(_ e: Entity, axis: Int, _ value: Double) {
        var t = e.transform
        var p = t.translation
        p[axis] = value
        t.translation = p
        document.perform("Move") { tx in tx.setTransform(e.id, t) }
    }

    private func setSize(_ e: Entity, _ size: Vec3, axis: Int, _ value: Double) {
        guard value > 0 else { return }
        var s = size
        s[axis] = value
        document.perform("Resize") { tx in tx.setContent(e.id, .box(size: s)) }
    }
}

/// Text field for a length in millimetres. Accepts `2400`, `2.4m`, `240 cm`.
struct LengthField: View {
    let label: String
    let value: Double
    let onCommit: (Double) -> Void
    @State private var text = ""

    init(_ label: String, value: Double, onCommit: @escaping (Double) -> Void) {
        self.label = label
        self.value = value
        self.onCommit = onCommit
    }

    var body: some View {
        TextField(label, text: $text)
            .onAppear { text = LengthFormatter.string(value) }
            .onChange(of: value) { _, new in text = LengthFormatter.string(new) }
            .onSubmit {
                if let v = LengthFormatter.parse(text) { onCommit(v) } else { text = LengthFormatter.string(value) }
            }
            .monospacedDigit()
    }
}
