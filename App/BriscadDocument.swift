import BriscadModel
import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    static let briscadDocument = UTType(exportedAs: "no.briscad.document")
}

/// SwiftUI document wrapper. The live state is `document`; snapshots are plain `Model` values.
/// `ReferenceFileDocument` requirements are nonisolated (SwiftUI writes on a background
/// queue), so this type is not main-actor bound; only `snapshot` touches the live model.
final class BriscadDocument: ReferenceFileDocument {
    typealias Snapshot = Model

    let document: BriscadModel.Document

    static var readableContentTypes: [UTType] { [.briscadDocument] }

    init() {
        document = Document()
    }

    init(configuration: ReadConfiguration) throws {
        document = Document(model: try ModelFile.read(configuration.file))
    }

    func snapshot(contentType: UTType) throws -> Model {
        // Autosave calls this on a background queue; the document keeps a mirror for that.
        document.latestModel
    }

    func fileWrapper(snapshot: Model, configuration: WriteConfiguration) throws -> FileWrapper {
        try ModelFile.write(snapshot)
    }
}
