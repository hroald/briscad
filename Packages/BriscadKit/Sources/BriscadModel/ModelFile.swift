import Foundation

/// On-disk representation. A `.briscad` document is a package directory:
///   manifest.json   – format name and schema version
///   model.json      – the model
///   assets/         – textures and imported files (later)
public enum ModelFile {
    public static let formatName = "briscad"
    public static let currentVersion = 1
    public static let manifestFileName = "manifest.json"
    public static let modelFileName = "model.json"

    public struct Manifest: Codable, Sendable, Equatable {
        public var format: String
        public var version: Int
        public var createdWith: String

        public init(format: String = ModelFile.formatName, version: Int = ModelFile.currentVersion, createdWith: String = "Briscad") {
            self.format = format
            self.version = version
            self.createdWith = createdWith
        }
    }

    public enum ReadError: Error, Equatable {
        case missingFile(String)
        case wrongFormat(String)
        case unsupportedVersion(Int)
    }

    public static func encode(_ model: Model) throws -> (manifest: Data, model: Data) {
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys, .prettyPrinted]
        return (try enc.encode(Manifest()), try enc.encode(model))
    }

    public static func decode(manifest manifestData: Data, model modelData: Data) throws -> Model {
        let dec = JSONDecoder()
        let manifest = try dec.decode(Manifest.self, from: manifestData)
        guard manifest.format == formatName else { throw ReadError.wrongFormat(manifest.format) }
        guard manifest.version <= currentVersion else { throw ReadError.unsupportedVersion(manifest.version) }
        // Future: run migrations from manifest.version to currentVersion here.
        return try dec.decode(Model.self, from: modelData)
    }

    public static let assetsDirectoryName = "assets"

    public static func write(_ model: Model) throws -> FileWrapper {
        let (manifest, modelData) = try encode(model)
        var files: [String: FileWrapper] = [
            manifestFileName: FileWrapper(regularFileWithContents: manifest),
            modelFileName: FileWrapper(regularFileWithContents: modelData),
        ]
        if !model.assets.isEmpty {
            let assets = FileWrapper(directoryWithFileWrappers: model.assets.mapValues { FileWrapper(regularFileWithContents: $0) })
            files[assetsDirectoryName] = assets
        }
        return FileWrapper(directoryWithFileWrappers: files)
    }

    public static func read(_ wrapper: FileWrapper) throws -> Model {
        guard let manifest = wrapper.fileWrappers?[manifestFileName]?.regularFileContents else {
            throw ReadError.missingFile(manifestFileName)
        }
        guard let modelData = wrapper.fileWrappers?[modelFileName]?.regularFileContents else {
            throw ReadError.missingFile(modelFileName)
        }
        var model = try decode(manifest: manifest, model: modelData)
        if let assets = wrapper.fileWrappers?[assetsDirectoryName]?.fileWrappers {
            for (name, file) in assets {
                if let data = file.regularFileContents { model.assets[name] = data }
            }
        }
        return model
    }
}
