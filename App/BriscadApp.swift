import AppKit
import BriscadDrawings
import BriscadGeometry
import BriscadIO
import BriscadModel
import BriscadReports
import BriscadTools
import PDFKit
import BriscadRender
import SwiftUI
import UniformTypeIdentifiers

@main
struct BriscadApp: App {
    @FocusedValue(\.briscadDocument) private var focusedDocument
    @FocusedValue(\.toolEnvironment) private var focusedEnvironment

    var body: some Scene {
        DocumentGroup(newDocument: { BriscadDocument() }) { configuration in
            ContentView(document: configuration.document)
                .focusedSceneValue(\.briscadDocument, configuration.document)
        }
        .defaultSize(width: 1280, height: 800)
        .commands {
            CommandGroup(after: .pasteboard) {
                Menu("Sett inn kjøkken") {
                    ForEach(KitchenPresets.Layout.allCases) { layout in
                        Menu(layout.title) {
                            ForEach(KitchenStyle.all) { style in
                                Button(style.name) {
                                    guard let env = focusedEnvironment else { return }
                                    let z = env.activeLevel.elevation
                                    let runs = KitchenPresets.runs(layout, origin: Vec2(1000, 1000), width: 5000, depth: 4000)
                                    let ctx = env.context
                                    env.document.perform("Sett inn kjøkken") { tx in
                                        let id = KitchenBuilder.build(name: "Kjøkken – \(style.name)", runs: runs, style: style, z: z, into: &tx, parent: ctx)
                                        _ = id
                                    }
                                }
                            }
                        }
                    }
                }
                Button("Legg til gulvlister i rommene på etasjen") {
                    guard let env = focusedEnvironment else { return }
                    let z = env.activeLevel.elevation
                    let lists = SkirtingBuilder.skirtings(for: env.model, z: z)
                    let root = env.model.rootID
                    env.document.perform("Gulvlister") { tx in
                        for (name, spec, anchor) in lists {
                            var e = Entity(name: name, content: .parametric(.skirting(spec)))
                            e.links.roomAnchor = anchor
                            tx.insert(e, parent: root)
                        }
                    }
                }
                .disabled(focusedEnvironment == nil)
                Button("Slett") { focusedEnvironment.map { SelectTool.deleteSelection($0) } }
                    .keyboardShortcut(.delete, modifiers: [])
                    .disabled(focusedEnvironment?.selection.isEmpty ?? true)
                Button("Velg alt") {
                    guard let env = focusedEnvironment else { return }
                    env.selection = Set(env.model.children(of: env.context).map { .entity($0.id) })
                }
                .keyboardShortcut("a", modifiers: [.command])
                .disabled(focusedEnvironment == nil)
                Button("Velg ingen") { focusedEnvironment?.selection.removeAll() }
                    .keyboardShortcut("a", modifiers: [.command, .shift])
                Button("Lag komponent") { focusedEnvironment?.setComponent() }
                    .keyboardShortcut("g", modifiers: [.command, .option])
                    .disabled(focusedEnvironment?.selection.entities.isEmpty ?? true)
                Button("Gjør unik") { focusedEnvironment?.setComponent(makeUnique: true) }
                    .disabled(focusedEnvironment?.selection.entities.isEmpty ?? true)
                Button("Dupliser") { focusedEnvironment?.duplicateSelection(offset: Vec3(500, 500, 0)) }
                    .keyboardShortcut("d", modifiers: [.command])
                    .disabled(focusedEnvironment?.selection.entities.isEmpty ?? true)
            }
            CommandMenu("Vis") {
                Button("Innvendig / utvendig") { focusedEnvironment.map { $0.interiorView.toggle() } }
                    .keyboardShortcut("i", modifiers: [.command])
                Button("Romnavn og areal") { focusedEnvironment.map { $0.showRoomLabels.toggle() } }
                    .keyboardShortcut("r", modifiers: [.command, .shift])
                Button("Teksturer") { focusedEnvironment.map { $0.showTextures.toggle() } }
                    .keyboardShortcut("t", modifiers: [.command, .shift])
                Button("Glass i vinduer") { focusedEnvironment.map { $0.showGlass.toggle() } }
                    .keyboardShortcut("g", modifiers: [.command, .shift])
                Button("Dørblad") { focusedEnvironment.map { $0.showDoors.toggle() } }
                    .keyboardShortcut("d", modifiers: [.command, .shift])
                Button("Fargekodet ventilasjon") { focusedEnvironment.map { $0.showSystemColors.toggle() } }
                    .keyboardShortcut("v", modifiers: [.command, .shift])
                Button("Fotorealistisk bilde…") { focusedEnvironment.map { $0.showPhotoRender = true } }
                    .keyboardShortcut("f", modifiers: [.command, .shift])
                Button("Møblering") { focusedEnvironment.map { $0.setFurnishing(!$0.showFurnishing) } }
                    .keyboardShortcut("m", modifiers: [.command, .shift])
                Button("Avviksmerker") { focusedEnvironment.map { $0.showBadges.toggle() } }
                    .keyboardShortcut("p", modifiers: [.command, .shift])
                Button("Skygger") { focusedEnvironment.map { $0.style.shadows.toggle() } }
                    .keyboardShortcut("s", modifiers: [.command, .shift])
                Menu("Stil") {
                    ForEach(RenderStyle.Mode.allCases) { m in
                        Button(m.title) { focusedEnvironment?.style.mode = m }
                    }
                }
                Button("Fjern alle hjelpelinjer") {
                    focusedEnvironment.map { env in env.document.perform("Hjelpelinjer") { tx in tx.modifySettings { $0.guides.removeAll() } } }
                }
                Button("Fjern snittplan") { focusedEnvironment?.sectionPlane = nil }
                    .disabled(focusedEnvironment?.sectionPlane == nil)
                Menu("Verktøy") {
                    ForEach(ToolID.allCases) { tool in
                        Button(tool.title) { focusedEnvironment?.setTool(tool) }
                    }
                }
                Divider()
                Menu("Etasje") {
                    ForEach(focusedEnvironment?.model.settings.sortedLevels ?? []) { level in
                        Button(level.name) { focusedEnvironment?.activeLevelID = level.id }
                    }
                }
            }
            CommandGroup(after: .saveItem) {
                Button("Importer underlag (bilde eller PDF)…") { importUnderlay() }
                    .keyboardShortcut("i", modifiers: [.command, .shift])
                    .disabled(focusedEnvironment == nil)
                Menu("Eksporter") {
                    if let env = focusedEnvironment, !env.selection.entities.isEmpty {
                        Text("Valgt: \(selectionName(env) ?? "\(env.selection.entities.count) objekter") – 3D, kappliste, mengder, etiketter og tegninger av deler tar bare det valgte")
                        Divider()
                    }
                    Button("Plantegninger (PDF)…") { exportPlans() }
                        .keyboardShortcut("e", modifiers: [.command, .shift])
                    Button("Plantegninger (DXF)…") { exportDXF() }
                    Button("Fasader (PDF)…") { exportFacades() }
                    Button("Oppriss av skaprekker (PDF)…") { exportKitchenElevations() }
                    Button("Snitt gjennom kameramålet (PDF)…") { exportSection() }
                    Button("3D-modell (USDZ, glTF, OBJ, STL)…") { exportMesh() }
                    Button("IFC for arkitekt (IFC4)…") { exportIFC() }
                    Divider()
                    Button("Kontroll mot TEK17 (PDF)…") { exportReport() }
                    Button("Kappliste og mengder (PDF)…") { exportCutList() }
                    Button("Mengder og kostnad (Excel)…") { exportXLSX() }
                    Button("Kostnadsoverslag (PDF)…") { exportCost() }
                    Button("Etiketter for deler (PDF)…") { exportLabels() }
                    Button("Verkstedtegning av badebrett (PDF)…") { exportTrayDrawings() }
                    Button("Arbeidstegning av deler (PDF)…") { exportPartsDrawing() }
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

    /// Places an image (or the first page of a PDF rendered at 150 dpi) on the active level,
    /// scaled as if the sheet were 1:100, then starts the calibrate tool.
    private func importUnderlay() {
        guard let env = focusedEnvironment else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .jpeg, .tiff, .heic, .pdf, UTType(filenameExtension: "dxf") ?? .data]
        panel.allowsMultipleSelection = false
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            if url.pathExtension.lowercased() == "dxf" {
                guard let text = try? String(contentsOf: url, encoding: .utf8) else { return }
                let drawing = DXFImporter.parse(text)
                let z = env.activeLevel.elevation
                let entities = DXFImporter.entities(for: drawing, z: z, namePrefix: "DXF \(url.deletingPathExtension().lastPathComponent)")
                let ctx = env.context
                env.document.perform("Import DXF") { tx in for e in entities { tx.insert(e, parent: ctx) } }
                env.selection = Set(entities.map { .entity($0.id) })
                env.status = "Imported \(drawing.segments.count) segments on \(drawing.layers.count) layers. Use Calibrate (C) if the scale is wrong."
                return
            }
            let dpi = 150.0
            var pngData: Data?
            var pixelSize = (0, 0)
            if url.pathExtension.lowercased() == "pdf" {
                guard let doc = PDFDocument(url: url), let page = doc.page(at: 0) else { return }
                let bounds = page.bounds(for: .mediaBox)
                let scale = dpi / 72
                let size = NSSize(width: bounds.width * scale, height: bounds.height * scale)
                let image = page.thumbnail(of: size, for: .mediaBox)
                guard let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff), let png = rep.representation(using: .png, properties: [:]) else { return }
                pngData = png
                pixelSize = (rep.pixelsWide, rep.pixelsHigh)
            } else {
                guard let image = NSImage(contentsOf: url), let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
                      let png = rep.representation(using: .png, properties: [:]) else { return }
                pngData = png
                pixelSize = (rep.pixelsWide, rep.pixelsHigh)
            }
            guard let data = pngData, pixelSize.0 > 0 else { return }
            // 1 px at 150 dpi on a 1:100 sheet = 25.4/150 mm paper = 16.9 mm model.
            let mmPerPixel = 25.4 / dpi * 100
            UnderlayImport.add(imageData: data, name: url.deletingPathExtension().lastPathComponent, pixelWidth: pixelSize.0, pixelHeight: pixelSize.1,
                               millimetresPerPixel: mmPerPixel, to: env)
        }
    }

    /// The selected objects, with everything inside them, when something is selected; the
    /// whole model otherwise.
    private func exportModel(_ model: Model) -> Model {
        let ids = focusedEnvironment?.selection.entities ?? []
        return ids.isEmpty ? model : model.subset(keeping: ids)
    }

    private func selectionName(_ env: ToolEnvironment) -> String? {
        let ids = env.selection.entities
        guard ids.count == 1, let id = ids.first else { return nil }
        return env.model[id]?.name
    }

    private func exportTrayDrawings() {
        guard let doc = focusedDocument else { return }
        let model = exportModel(doc.document.model)
        let base = focusedEnvironment.flatMap(selectionName) ?? "badebrett"
        save(name: "verkstedtegning \(base).pdf", type: .pdf) { url, name in
            var o = TrayDrawing.Options(); o.projectName = name
            let pages = TrayDrawing.pages(for: model, options: o)
            guard !pages.isEmpty else { NSSound.beep(); return }
            try? PDFExporter.write(pages, to: url)
        }
    }

    /// Top, front and a full-size section of an object built of named pieces, with its parts.
    private func exportPartsDrawing() {
        guard let doc = focusedDocument else { return }
        let model = exportModel(doc.document.model)
        let base = focusedEnvironment.flatMap(selectionName) ?? "deler"
        save(name: "arbeidstegning \(base).pdf", type: .pdf) { url, name in
            var o = PartsDrawing.Options(); o.projectName = name; o.title = "Arbeidstegning \(base)"
            guard let page = PartsDrawing.page(for: model, options: o) else { NSSound.beep(); return }
            try? PDFExporter.write([page], to: url)
        }
    }

    private func exportMesh() {
        guard let doc = focusedDocument else { return }
        let model = exportModel(doc.document.model)
        let panel = NSSavePanel()
        panel.allowedContentTypes = MeshExporter.supportedFormats.compactMap { UTType(filenameExtension: $0.fileExtension) }
        panel.nameFieldStringValue = "modell.usdz"
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            try? MeshExporter.export(model, to: url)
        }
    }

    /// The current section plane if there is one; otherwise a section looking the way the
    /// camera looks (nearest compass direction), cut at the camera target.
    private func exportSection() {
        guard let doc = focusedDocument, let env = focusedEnvironment else { return }
        if let plane = env.sectionPlane {
            save(name: "snitt.pdf", type: .pdf) { url, name in
                var options = ElevationDrawing.Options()
                options.projectName = name
                let title = abs(plane.normal.z) > 0.9 ? "Horisontalsnitt +\(String(format: "%.2f", plane.point.z / 1000))" : "Snitt"
                let page = ElevationDrawing.section(for: doc.document.model, planePoint: plane.point, normal: plane.normal, title: title, options: options)
                try? PDFExporter.write([page], to: url)
            }
            return
        }
        let f = env.camera.forward
        let direction: ElevationDrawing.Direction = abs(f.x) > abs(f.y) ? (f.x > 0 ? .west : .east) : (f.y > 0 ? .south : .north)
        let distance = env.camera.target.dot(direction.viewDirection)
        save(name: "snitt.pdf", type: .pdf) { url, name in
            var options = ElevationDrawing.Options()
            options.projectName = name
            let page = ElevationDrawing.section(for: doc.document.model, direction: direction, at: distance, title: "Snitt (\(direction.title.lowercased()))", options: options)
            try? PDFExporter.write([page], to: url)
        }
    }

    private func exportFacades() {
        guard let doc = focusedDocument else { return }
        save(name: "fasader.pdf", type: .pdf) { url, name in
            var options = ElevationDrawing.Options()
            options.projectName = name
            try? PDFExporter.write(ElevationDrawing.facades(for: doc.document.model, options: options), to: url)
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
        let model = exportModel(doc.document.model)
        save(name: "kappliste.pdf", type: .pdf) { url, name in
            try? PDFExporter.write(Reports.cutListPages(model: model, projectName: name), to: url)
        }
    }

    private func exportIFC() {
        guard let doc = focusedDocument else { return }
        save(name: "modell.ifc", type: UTType(filenameExtension: "ifc") ?? .data) { url, name in
            try? IFCExporter.write(doc.document.model, to: url, projectName: name)
        }
    }

    private func exportXLSX() {
        guard let doc = focusedDocument else { return }
        let model = exportModel(doc.document.model)
        save(name: "mengder.xlsx", type: UTType(filenameExtension: "xlsx") ?? .data) { url, _ in
            try? XLSXWriter.write(Reports.quantitiesWorkbook(model: model), to: url)
        }
    }

    private func exportCost() {
        guard let doc = focusedDocument else { return }
        let model = exportModel(doc.document.model)
        save(name: "kostnadsoverslag.pdf", type: .pdf) { url, name in
            try? PDFExporter.write(Reports.costPages(model: model, projectName: name), to: url)
        }
    }

    private func exportLabels() {
        guard let doc = focusedDocument else { return }
        let model = exportModel(doc.document.model)
        save(name: "etiketter.pdf", type: .pdf) { url, name in
            try? PDFExporter.write(Reports.labelPages(model: model, projectName: name), to: url)
        }
    }

    private func exportKitchenElevations() {
        guard let doc = focusedDocument else { return }
        save(name: "oppriss-kjokken.pdf", type: .pdf) { url, name in
            var o = KitchenElevation.Options()
            o.projectName = name
            try? PDFExporter.write(KitchenElevation.pages(for: doc.document.model, options: o), to: url)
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


struct ToolEnvironmentKey: FocusedValueKey {
    typealias Value = ToolEnvironment
}

extension FocusedValues {
    var toolEnvironment: ToolEnvironment? {
        get { self[ToolEnvironmentKey.self] }
        set { self[ToolEnvironmentKey.self] = newValue }
    }
}
