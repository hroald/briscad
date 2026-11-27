import BriscadCore
import BriscadGeometry
import BriscadModel
import Foundation
import simd

/// Binary glTF 2.0 (.glb) or text glTF with an embedded buffer (.gltf): one node per
/// entity, one primitive per material slot, PBR base colours from the material library.
/// Metres, Y up, world coordinates baked into the vertices.
public enum GLTFExporter {
    public static func write(_ model: Model, to url: URL) throws {
        let (json, bin) = build(model)
        if url.pathExtension.lowercased() == "gltf" {
            var j = json
            var buffers = j["buffers"] as! [[String: Any]]
            buffers[0]["uri"] = "data:application/octet-stream;base64," + bin.base64EncodedString()
            j["buffers"] = buffers
            try JSONSerialization.data(withJSONObject: j, options: [.prettyPrinted, .sortedKeys]).write(to: url)
            return
        }
        try glb(json: json, bin: bin).write(to: url)
    }

    static func glb(json: [String: Any], bin: Data) throws -> Data {
        var jsonData = try JSONSerialization.data(withJSONObject: json, options: [.sortedKeys])
        while jsonData.count % 4 != 0 { jsonData.append(0x20) }
        var binData = bin
        while binData.count % 4 != 0 { binData.append(0) }
        func le32(_ v: Int) -> Data { var x = UInt32(v).littleEndian; return Data(bytes: &x, count: 4) }
        var out = Data()
        out += le32(0x46546C67); out += le32(2); out += le32(12 + 8 + jsonData.count + 8 + binData.count)
        out += le32(jsonData.count); out += le32(0x4E4F534A); out += jsonData
        out += le32(binData.count); out += le32(0x004E4942); out += binData
        return out
    }

    static func build(_ model: Model) -> (json: [String: Any], bin: Data) {
        var bin = Data()
        var bufferViews: [[String: Any]] = [], accessors: [[String: Any]] = []
        var materials: [[String: Any]] = [], materialIndex: [String: Int] = [:]
        var meshes: [[String: Any]] = [], nodes: [[String: Any]] = []
        func align() { while bin.count % 4 != 0 { bin.append(0) } }
        func addView(_ data: Data, target: Int) -> Int {
            align()
            bufferViews.append(["buffer": 0, "byteOffset": bin.count, "byteLength": data.count, "target": target])
            bin += data
            return bufferViews.count - 1
        }
        func material(for e: Entity, slot: Int) -> Int {
            let id = e.materialID(slot: slot)
            let m = MaterialLibrary.material(id)
            var c = m?.color ?? (e.displayColor ?? SIMD4(0.9, 0.9, 0.88, 1))
            if let painted = e.color { c = painted }
            let key = "\(id)|\(c)"
            if let i = materialIndex[key] { return i }
            var mat: [String: Any] = [
                "name": m?.name ?? id,
                "pbrMetallicRoughness": ["baseColorFactor": [Double(c.x), Double(c.y), Double(c.z), Double(c.w)],
                                         "metallicFactor": id == "steel" ? 0.8 : 0.0, "roughnessFactor": id.contains("glass") ? 0.1 : 0.7],
                "doubleSided": true,
            ]
            if c.w < 0.999 { mat["alphaMode"] = "BLEND" }
            materials.append(mat)
            materialIndex[key] = materials.count - 1
            return materials.count - 1
        }
        for e in model.drawableEntities {
            guard let mesh = e.localMesh(), !mesh.isEmpty else { continue }
            let world = model.worldTransform(of: e.id)
            var pos: [Float] = [], nrm: [Float] = []
            var lo = SIMD3<Float>(repeating: .greatestFiniteMagnitude), hi = -lo
            for i in mesh.positions.indices {
                let p = world.apply(toPoint: mesh.positions[i]) / 1000
                let n = world.apply(toNormal: mesh.normals[i])
                let q = SIMD3<Float>(Float(p.x), Float(p.z), Float(-p.y))
                lo = simd_min(lo, q); hi = simd_max(hi, q)
                pos += [q.x, q.y, q.z]
                nrm += [Float(n.x), Float(n.z), Float(-n.y)]
            }
            let posView = addView(pos.withUnsafeBufferPointer { Data(buffer: $0) }, target: 34962)
            accessors.append(["bufferView": posView, "componentType": 5126, "count": mesh.positions.count, "type": "VEC3",
                              "min": [lo.x, lo.y, lo.z].map(Double.init), "max": [hi.x, hi.y, hi.z].map(Double.init)])
            let posAcc = accessors.count - 1
            let nrmView = addView(nrm.withUnsafeBufferPointer { Data(buffer: $0) }, target: 34962)
            accessors.append(["bufferView": nrmView, "componentType": 5126, "count": mesh.positions.count, "type": "VEC3"])
            let nrmAcc = accessors.count - 1
            var bySlot: [UInt8: [UInt32]] = [:]
            for t in 0..<mesh.triangleCount {
                bySlot[mesh.slot(ofTriangle: t), default: []] += [mesh.indices[t * 3], mesh.indices[t * 3 + 1], mesh.indices[t * 3 + 2]]
            }
            var prims: [[String: Any]] = []
            for (slot, idx) in bySlot.sorted(by: { $0.key < $1.key }) {
                let view = addView(idx.withUnsafeBufferPointer { Data(buffer: $0) }, target: 34963)
                accessors.append(["bufferView": view, "componentType": 5125, "count": idx.count, "type": "SCALAR"])
                prims.append(["attributes": ["POSITION": posAcc, "NORMAL": nrmAcc], "indices": accessors.count - 1,
                              "material": material(for: e, slot: Int(slot)), "mode": 4])
            }
            meshes.append(["name": e.name, "primitives": prims])
            nodes.append(["name": e.name, "mesh": meshes.count - 1])
        }
        let json: [String: Any] = [
            "asset": ["version": "2.0", "generator": "Briscad"],
            "scene": 0,
            "scenes": [["name": "Briscad", "nodes": Array(nodes.indices)]],
            "nodes": nodes, "meshes": meshes, "materials": materials,
            "accessors": accessors, "bufferViews": bufferViews,
            "buffers": [["byteLength": bin.count]],
        ]
        return (json, bin)
    }
}
