import BriscadCore
import BriscadGeometry
import BriscadModel
import Foundation
import ModelIO

/// Exports the whole model as one mesh per entity, in metres, Z up converted to Y up
/// for the file formats that expect it.
public enum MeshExporter {
    public enum Format: String, CaseIterable, Sendable {
        case obj, usdz, usda, stl, glb, gltf, ifc
        public var fileExtension: String { rawValue }
    }

    /// Builds an MDLAsset from the model.
    public static func asset(for model: Model, yUp: Bool = true) -> MDLAsset {
        let allocator = MDLMeshBufferDataAllocator()
        let asset = MDLAsset(bufferAllocator: allocator)
        for e in model.drawableEntities where model.isVisible(e.id) {
            guard let mesh = e.localMesh(), !mesh.isEmpty else { continue }
            let world = model.worldTransform(of: e.id)
            let color = e.displayColor ?? SIMD4<Float>(0.9, 0.9, 0.88, 1)
            var positions: [SIMD3<Float>] = []
            var normals: [SIMD3<Float>] = []
            positions.reserveCapacity(mesh.positions.count)
            for i in mesh.positions.indices {
                var p = world.apply(toPoint: mesh.positions[i]) / 1000      // mm → m
                var n = world.apply(toNormal: mesh.normals[i])
                if yUp { p = Vec3(p.x, p.z, -p.y); n = Vec3(n.x, n.z, -n.y) }
                positions.append(p.float)
                normals.append(n.float)
            }
            let vertexCount = positions.count
            let posData = Data(bytes: positions, count: vertexCount * MemoryLayout<SIMD3<Float>>.stride)
            let nrmData = Data(bytes: normals, count: vertexCount * MemoryLayout<SIMD3<Float>>.stride)
            let indexData = Data(bytes: mesh.indices, count: mesh.indices.count * MemoryLayout<UInt32>.stride)
            let descriptor = MDLVertexDescriptor()
            descriptor.attributes[0] = MDLVertexAttribute(name: MDLVertexAttributePosition, format: .float3, offset: 0, bufferIndex: 0)
            descriptor.attributes[1] = MDLVertexAttribute(name: MDLVertexAttributeNormal, format: .float3, offset: 0, bufferIndex: 1)
            descriptor.layouts[0] = MDLVertexBufferLayout(stride: MemoryLayout<SIMD3<Float>>.stride)
            descriptor.layouts[1] = MDLVertexBufferLayout(stride: MemoryLayout<SIMD3<Float>>.stride)
            let material = MDLMaterial(name: e.name, scatteringFunction: MDLScatteringFunction())
            let base = MDLMaterialProperty(name: "baseColor", semantic: .baseColor, float4: SIMD4<Float>(color.x, color.y, color.z, 1))
            material.setProperty(base)
            let submesh = MDLSubmesh(indexBuffer: allocator.newBuffer(with: indexData, type: .index), indexCount: mesh.indices.count,
                                     indexType: .uInt32, geometryType: .triangles, material: material)
            let mdl = MDLMesh(vertexBuffers: [allocator.newBuffer(with: posData, type: .vertex), allocator.newBuffer(with: nrmData, type: .vertex)],
                              vertexCount: vertexCount, descriptor: descriptor, submeshes: [submesh])
            mdl.name = e.name
            asset.add(mdl)
        }
        return asset
    }

    public static func export(_ model: Model, to url: URL) throws {
        let ext = url.pathExtension.lowercased()
        if ext == "glb" || ext == "gltf" {
            try GLTFExporter.write(model, to: url)
            return
        }
        if ext == "ifc" {
            try IFCExporter.write(model, to: url)
            return
        }
        if ext == "usdz" || ext == "usda" {
            try USDExporter.write(model, to: url)
            return
        }
        guard MDLAsset.canExportFileExtension(ext) else { throw CocoaError(.fileWriteUnsupportedScheme) }
        try asset(for: model).export(to: url)
    }

    public static var supportedFormats: [Format] {
        Format.allCases.filter { [.usdz, .usda, .glb, .gltf, .ifc].contains($0) || MDLAsset.canExportFileExtension($0.fileExtension) }
    }
}
