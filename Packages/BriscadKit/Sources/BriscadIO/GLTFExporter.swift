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
        var lights: [[String: Any]] = [], usesEmissiveStrength = false
        // Image textures: each asset embedded once; projected (tiled) materials get a texture
        // transform for their tile size over box-mapped coordinates in metres.
        var images: [[String: Any]] = [], textures: [[String: Any]] = [], imageIndex: [String: Int] = [:]
        var usesTextureTransform = false
        func texture(for asset: String, data baked: Data? = nil) -> Int? {
            if let i = imageIndex[asset] { return i }
            guard let data = baked ?? model.assets[asset] else { return nil }
            let mime = asset.lowercased().hasSuffix(".png") ? "image/png" : "image/jpeg"
            align()
            bufferViews.append(["buffer": 0, "byteOffset": bin.count, "byteLength": data.count])
            bin += data
            images.append(["bufferView": bufferViews.count - 1, "mimeType": mime, "name": asset])
            textures.append(["source": images.count - 1, "sampler": 0])
            imageIndex[asset] = textures.count - 1
            return textures.count - 1
        }
        func align() { while bin.count % 4 != 0 { bin.append(0) } }
        func addView(_ data: Data, target: Int) -> Int {
            align()
            bufferViews.append(["buffer": 0, "byteOffset": bin.count, "byteLength": data.count, "target": target])
            bin += data
            return bufferViews.count - 1
        }
        func material(for e: Entity, slot: Int) -> Int {
            let id = e.materialID(slot: slot)
            let m = model.settings.material(id)
            var c = m?.color ?? (e.displayColor ?? SIMD4(0.9, 0.9, 0.88, 1))
            if let painted = e.color { c = painted }
            let key = "\(id)|\(c)"
            if let i = materialIndex[key] { return i }
            var mat: [String: Any] = [
                "name": m?.name ?? id,
                "pbrMetallicRoughness": ["baseColorFactor": [Double(c.x), Double(c.y), Double(c.z), Double(c.w)],
                                         "metallicFactor": Double(m?.pbrMetallic ?? 0), "roughnessFactor": Double(m?.pbrRoughness ?? 0.8)],
                "doubleSided": true,
            ]
            if c.w < 0.999 { mat["alphaMode"] = "BLEND" }
            // Image textures as they are; the app's procedural patterns (slat panels, plaster,
            // tiles, brick) baked to a seamless tile, so renderers get them too.
            var tex0: Int? = nil
            if let m, let asset = m.imageAsset { tex0 = texture(for: asset) }
            else if let m, m.hasTexture, m.pattern != .image {
                let key = "proc-\(m.id).png"
                tex0 = imageIndex[key] ?? TextureBake.png(m).flatMap { texture(for: key, data: $0) }
            }
            if let m, let t = tex0 {
                var pbr = mat["pbrMetallicRoughness"] as! [String: Any]
                var tex: [String: Any] = ["index": t, "texCoord": 0]
                if m.uvMapped != true {
                    // Tiled like the viewport: the image alone (white factor), one tile per `scale` mm.
                    let k = 1000 / max(m.scale, 1)
                    tex["extensions"] = ["KHR_texture_transform": ["scale": [k, k]]]
                    usesTextureTransform = true
                    pbr["baseColorFactor"] = [1.0, 1.0, 1.0, Double(c.w)]
                }
                pbr["baseColorTexture"] = tex
                mat["pbrMetallicRoughness"] = pbr
            }
            if let m, m.isEmissive {
                // Lamp diffusers glow; the fittings' light comes from the punctual lights below.
                mat["emissiveFactor"] = [Double(c.x), Double(c.y), Double(c.z)]
                mat["extensions"] = ["KHR_materials_emissive_strength": ["emissiveStrength": Double(m.emission ?? 1) * 4]]
                usesEmissiveStrength = true
            }
            materials.append(mat)
            materialIndex[key] = materials.count - 1
            return materials.count - 1
        }
        for e in model.drawableEntities where model.isVisible(e.id) {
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
            // Texture coordinates when any slot is image-textured: the mesh's own (imported
            // models), else box-mapped from the world position in metres on the face's dominant
            // axis (the viewport's projection, scaled per material by its texture transform).
            let textured = Set((0..<mesh.triangleCount).map { Int(mesh.slot(ofTriangle: $0)) }).contains { slot in
                model.settings.material(e.materialID(slot: slot)).map { $0.imageAsset != nil || $0.hasTexture } ?? false
            }
            var uvAcc: Int? = nil
            if textured {
                var uv: [Float] = []
                uv.reserveCapacity(mesh.positions.count * 2)
                let own = mesh.uvs.count == mesh.positions.count
                for i in mesh.positions.indices {
                    if own {
                        uv += [Float(mesh.uvs[i].x), Float(1 - mesh.uvs[i].y)]
                    } else {
                        let p = world.apply(toPoint: mesh.positions[i]) / 1000
                        let n = world.apply(toNormal: mesh.normals[i])
                        let a = abs(n.x), b = abs(n.y), c = abs(n.z)
                        let (u, v) = a >= b && a >= c ? (p.y, p.z) : (b >= c ? (p.x, p.z) : (p.x, p.y))
                        uv += [Float(u), Float(-v)]
                    }
                }
                let uvView = addView(uv.withUnsafeBufferPointer { Data(buffer: $0) }, target: 34962)
                accessors.append(["bufferView": uvView, "componentType": 5126, "count": mesh.positions.count, "type": "VEC2"])
                uvAcc = accessors.count - 1
            }
            var bySlot: [UInt8: [UInt32]] = [:]
            for t in 0..<mesh.triangleCount {
                bySlot[mesh.slot(ofTriangle: t), default: []] += [mesh.indices[t * 3], mesh.indices[t * 3 + 1], mesh.indices[t * 3 + 2]]
            }
            var prims: [[String: Any]] = []
            for (slot, idx) in bySlot.sorted(by: { $0.key < $1.key }) {
                let view = addView(idx.withUnsafeBufferPointer { Data(buffer: $0) }, target: 34963)
                accessors.append(["bufferView": view, "componentType": 5125, "count": idx.count, "type": "SCALAR"])
                var attrs: [String: Int] = ["POSITION": posAcc, "NORMAL": nrmAcc]
                if let uvAcc { attrs["TEXCOORD_0"] = uvAcc }
                prims.append(["attributes": attrs, "indices": accessors.count - 1,
                              "material": material(for: e, slot: Int(slot)), "mode": 4])
            }
            meshes.append(["name": e.name, "primitives": prims])
            nodes.append(["name": e.name, "mesh": meshes.count - 1])
        }
        // Light fittings as KHR_lights_punctual: spots for directed sources, points otherwise;
        // intensity in candela from the fitting's flux and beam.
        for e in model.allEntities where model.isVisible(e.id) {
            guard let spec = e.content.light else { continue }
            let world = model.worldTransform(of: e.id)
            let rgb = spec.colorRGB
            for em in spec.emitters {
                let p = world.apply(toPoint: em.position) / 1000
                var light: [String: Any] = ["color": [rgb.x, rgb.y, rgb.z]]
                var node: [String: Any] = ["name": e.name + " (lys)", "translation": [p.x, p.z, -p.y]]
                if let dir = em.direction, spec.beamAngle < 180 {
                    let d = world.apply(toNormal: dir)
                    let g = simd_normalize(SIMD3<Double>(d.x, d.z, -d.y))
                    let q = simd_quatd(from: SIMD3<Double>(0, 0, -1), to: g)
                    let outer = min(Double.pi / 2, spec.beamAngle * Double.pi / 360)
                    light["type"] = "spot"
                    light["spot"] = ["outerConeAngle": outer, "innerConeAngle": outer * 0.6]
                    light["intensity"] = em.lumens / (2 * Double.pi * (1 - cos(outer)))
                    node["rotation"] = [q.imag.x, q.imag.y, q.imag.z, q.real]
                } else {
                    light["type"] = "point"
                    light["intensity"] = em.lumens / (4 * Double.pi)
                }
                lights.append(light)
                node["extensions"] = ["KHR_lights_punctual": ["light": lights.count - 1]]
                nodes.append(node)
            }
        }
        var used: [String] = []
        if !lights.isEmpty { used.append("KHR_lights_punctual") }
        if usesEmissiveStrength { used.append("KHR_materials_emissive_strength") }
        if usesTextureTransform { used.append("KHR_texture_transform") }
        var json: [String: Any] = [
            "asset": ["version": "2.0", "generator": "Briscad"],
            "scene": 0,
            "scenes": [["name": "Briscad", "nodes": Array(nodes.indices)]],
            "nodes": nodes, "meshes": meshes, "materials": materials,
            "accessors": accessors, "bufferViews": bufferViews,
            "buffers": [["byteLength": bin.count]],
        ]
        if !used.isEmpty { json["extensionsUsed"] = used }
        if !images.isEmpty {
            json["images"] = images
            json["textures"] = textures
            json["samplers"] = [["magFilter": 9729, "minFilter": 9987, "wrapS": 10497, "wrapT": 10497]]
        }
        if !lights.isEmpty { json["extensions"] = ["KHR_lights_punctual": ["lights": lights]] }
        return (json, bin)
    }
}
