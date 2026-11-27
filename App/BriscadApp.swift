import AppKit
import BriscadDrawings
import BriscadModel
import BriscadReports
import SwiftUI
import UniformTypeIdentifiers

@main
struct BriscadApp: App {
    @FocusedValue(\.briscadDocument) private var focusedDocument

    var body: some Scene {
        DocumentGroup(newDocument: { BriscadDocument() }) { configuration in
            ContentView(document: configuration.document)
                .focusedSceneValue(\.briscadDocument, configuration.document)
        }
        .defaultSize(width: 1280, height: 800)
        .commands {
            CommandGroup(after: .saveItem) {
                Menu("Eksporter") {
                    Button("Plantegninger (PDF)…") { exportPlans() }
                        .keyboardShortcut("e", modifiers: [.command, .shift])
                    Button("Plantegninger (DXF)…") { exportDXF() }
                    Divider()
                    Button("Kontroll mot TEK17 (PDF)…") { exportReport() }
                    Button("Kappliste og mengder (PDF)…") { exportCutList() }
                }
                .disabled(focusedDocument == nil)
            }
        }
    }

    private func save(name: String, type: UTType, _ body: @escaping (URL, String) -> Void) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [type]
        panel.nameFieldStringValue = name
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            body(url, url.deletingPathExtension().lastPathComponent)
        }
    }

    private func exportDXF() {
        guard let doc = focusedDocument else { return }
        save(name: "plantegning.dxf", type: UTType(filenameExtension: "dxf") ?? .data) { url, _ in
            let pages = PlanDrawing.pages(for: doc.document.model)
            for (i, page) in pages.enumerated() {
                let target = pages.count == 1 ? url : url.deletingPathExtension().appendingPathExtension("\(i + 1).dxf")
                try? DXFExporter.write(page, to: target, scale: 100)
            }
        }
    }

    private func exportReport() {
        guard let doc = focusedDocument else { return }
        save(name: "kontroll-tek17.pdf", type: .pdf) { url, name in
            try? PDFExporter.write(Reports.compliancePages(model: doc.document.model, projectName: name), to: url)
        }
    }

    private func exportCutList() {
        guard let doc = focusedDocument else { return }
        save(name: "kappliste.pdf", type: .pdf) { url, name in
            try? PDFExporter.write(Reports.cutListPages(model: doc.document.model, projectName: name), to: url)
        }
    }

    private func exportPlans() {
        guard let doc = focusedDocument else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = "plantegninger.pdf"
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            var options = PlanDrawing.Options()
            options.projectName = url.deletingPathExtension().lastPathComponent
            let pages = PlanDrawing.pages(for: doc.document.model, options: options)
            try? PDFExporter.write(pages, to: url)
        }
    }
}

struct BriscadDocumentKey: FocusedValueKey {
    typealias Value = BriscadDocument
}

extension FocusedValues {
    var briscadDocument: BriscadDocument? {
        get { self[BriscadDocumentKey.self] }
        set { self[BriscadDocumentKey.self] = newValue }
    }
}
