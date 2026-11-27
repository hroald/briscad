import AppKit
import BriscadDrawings
import BriscadModel
import SwiftUI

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
                Button("Eksporter plantegninger (PDF)…") { exportPlans() }
                    .keyboardShortcut("e", modifiers: [.command, .shift])
                    .disabled(focusedDocument == nil)
            }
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
