import AppKit
import BriscadCore
import BriscadIO
import BriscadModel
import BriscadTools
import SwiftUI
import UniformTypeIdentifiers

/// Imports an image, or a downloaded scan folder, as a document material and selects it
/// for the paint tool.
@MainActor
enum TextureImporter {
    static func run(_ env: ToolEnvironment) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.image, .folder]
        panel.message = "Velg et bilde eller en nedlastet teksturmappe (f.eks. Quixel Megascans fra Fab)."
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            do {
                let r = try TextureImport.load(url)
                env.document.perform("Importer tekstur") { tx in
                    tx.setAsset(r.assetName, r.data)
                    tx.modifySettings { $0.customMaterials.append(r.material) }
                }
                env.defaults.paintMaterial = r.material.id
                env.showTextures = true
                env.setTool(.paint)
                env.status = "«\(r.material.name)» importert (flis \(Int(r.material.scale)) mm). Klikk på flater for å male."
            } catch {
                let alert = NSAlert()
                alert.messageText = "Kunne ikke importere teksturen"
                alert.informativeText = "\(error)"
                alert.runModal()
            }
        }
    }
}

/// Imported textures with their tile size, and the document's tags with visibility.
struct TagsAndTexturesSection: View {
    let env: ToolEnvironment
    @State private var newTag = ""

    var body: some View {
        Form {
            Section("Tagger (lag)") {
                ForEach(env.model.settings.tags) { tag in
                    HStack {
                        Button { modifyTag(tag.id) { $0.visible.toggle() } } label: {
                            Image(systemName: tag.visible ? "eye" : "eye.slash")
                        }
                        .buttonStyle(.borderless)
                        TextField("", text: Binding(get: { tag.name }, set: { v in modifyTag(tag.id) { $0.name = v } }), prompt: Text("Navn"))
                            .labelsHidden()
                        Text("\(env.model.allEntities.filter { $0.tag == tag.id }.count)").foregroundStyle(.tertiary).monospacedDigit()
                        Button { assign(tag.id) } label: { Image(systemName: "tag") }
                            .buttonStyle(.borderless)
                            .help("Gi de valgte objektene denne taggen")
                            .disabled(env.selection.entities.isEmpty)
                        Button { remove(tag.id) } label: { Image(systemName: "minus.circle") }.buttonStyle(.borderless)
                    }
                }
                HStack {
                    TextField("", text: $newTag, prompt: Text("Ny tagg")).labelsHidden()
                    Button("Legg til") {
                        let name = newTag.trimmingCharacters(in: .whitespaces)
                        guard !name.isEmpty else { return }
                        env.document.perform("Tag") { tx in tx.modifySettings { $0.tags.append(Tag(name: name)) } }
                        newTag = ""
                    }
                }
                if !env.selection.entities.isEmpty {
                    Button("Fjern tagg fra valgte") { assign(nil) }
                }
            }
            Section("Importerte teksturer") {
                ForEach(env.model.settings.customMaterials) { m in
                    HStack {
                        Text(m.name)
                        Spacer()
                        TextField("", value: Binding(get: { m.scale }, set: { v in modifyMaterial(m.id) { $0.scale = max(50, v) } }), format: .number)
                            .labelsHidden()
                            .frame(width: 60).multilineTextAlignment(.trailing)
                        Text("mm").foregroundStyle(.secondary)
                    }
                }
                Button("Importer tekstur…") { TextureImporter.run(env) }
            }
        }
        .formStyle(.grouped)
    }

    private func modifyTag(_ id: UUID, _ body: @escaping (inout Tag) -> Void) {
        env.document.perform("Tag") { tx in tx.modifySettings { s in if let i = s.tags.firstIndex(where: { $0.id == id }) { body(&s.tags[i]) } } }
    }

    private func modifyMaterial(_ id: String, _ body: @escaping (inout BriscadCore.Material) -> Void) {
        env.document.perform("Material") { tx in tx.modifySettings { s in if let i = s.customMaterials.firstIndex(where: { $0.id == id }) { body(&s.customMaterials[i]) } } }
    }

    private func assign(_ tag: UUID?) {
        let ids = env.selection.entities
        env.document.perform("Tag") { tx in for id in ids { tx.setTag(id, tag) } }
    }

    private func remove(_ id: UUID) {
        let tagged = env.model.allEntities.filter { $0.tag == id }.map(\.id)
        env.document.perform("Tag") { tx in
            for e in tagged { tx.setTag(e, nil) }
            tx.modifySettings { $0.tags.removeAll { $0.id == id } }
        }
    }
}
