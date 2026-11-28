import BriscadGeometry
import Foundation

/// On-disk representation. A `.briscad` document is a package directory:
///   manifest.json   – format name and schema version
///   model.json      – the model
///   assets/         – textures and imported files
///   meshes/         – large meshes (imported models) as binary, one file per distinct mesh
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
        let r = try encodeWithMeshes(model)
        return (r.manifest, r.model)
    }

    /// Also returns the large meshes as binary files (by content hash) for the `meshes` folder.
    public static func encodeWithMeshes(_ model: Model) throws -> (manifest: Data, model: Data, meshes: [String: Data]) {
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes]
        let store = MeshBlobStore()
        enc.userInfo[MeshBlobStore.key] = store
        let m = try enc.encode(model)
        return (try enc.encode(Manifest()), m, store.blobs)
    }

    public static func decode(manifest manifestData: Data, model modelData: Data, meshes: [String: Data] = [:]) throws -> Model {
        let dec = JSONDecoder()
        dec.userInfo[MeshBlobStore.key] = MeshBlobStore(blobs: meshes)
        let manifest = try dec.decode(Manifest.self, from: manifestData)
        guard manifest.format == formatName else { throw ReadError.wrongFormat(manifest.format) }
        guard manifest.version <= currentVersion else { throw ReadError.unsupportedVersion(manifest.version) }
        // Future: run migrations from manifest.version to currentVersion here.
        return try dec.decode(Model.self, from: modelData)
    }

    public static let assetsDirectoryName = "assets"
    public static let meshesDirectoryName = "meshes"

    public static func write(_ model: Model) throws -> FileWrapper {
        let (manifest, modelData, meshes) = try encodeWithMeshes(model)
        var files: [String: FileWrapper] = [
            manifestFileName: FileWrapper(regularFileWithContents: manifest),
            modelFileName: FileWrapper(regularFileWithContents: modelData),
        ]
        if !model.assets.isEmpty {
            let assets = FileWrapper(directoryWithFileWrappers: model.assets.mapValues { FileWrapper(regularFileWithContents: $0) })
            files[assetsDirectoryName] = assets
        }
        if !meshes.isEmpty {
            files[meshesDirectoryName] = FileWrapper(directoryWithFileWrappers: meshes.mapValues { FileWrapper(regularFileWithContents: $0) })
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
        var meshes: [String: Data] = [:]
        for (name, file) in wrapper.fileWrappers?[meshesDirectoryName]?.fileWrappers ?? [:] {
            if let d = file.regularFileContents { meshes[name] = d }
        }
        var model = try decode(manifest: manifest, model: modelData, meshes: meshes)
        if let assets = wrapper.fileWrappers?[assetsDirectoryName]?.fileWrappers {
            for (name, file) in assets {
                if let data = file.regularFileContents { model.assets[name] = data }
            }
        }
        return model
    }
}
