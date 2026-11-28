import BriscadCore
import BriscadGeometry
import Foundation
import simd

/// Reads glTF 2.0 (.glb, or .gltf with embedded or neighbouring buffers and images) into one
/// mesh in Briscad's frame (millimetres, Z up: x = X, y = −Z, z = Y), with a material slot per
/// glTF material and texture coordinates for image-mapped materials. The model is moved so
/// its footprint is centred on the origin and it stands on z = 0.
public enum GLTFImporter {
    public struct ImportedMaterial: Sendable {
        public var name: String
        /// Linear base colour factor (RGBA).
        public var color: SIMD4<Float>
        public var roughness: Float
        public var metallic: Float
        /// Base colour image (PNG or JPEG bytes) and its file extension.
        public var image: Data?
        public var imageExtension: String
        public var normalImage: Data?
    }

    public struct Result: Sendable {
        public var mesh: TriMesh
        public var materials: [ImportedMaterial]
        /// Overall size before placement, mm.
        public var size: Vec3
    }

    public enum ImportError: Error, CustomStringConvertible {
        case notGLTF, missingBuffer(String), unsupported(String)
        public var description: String {
            switch self {
            case .notGLTF: "Ikke en glTF-fil"
            case .missingBuffer(let s): "Mangler buffer: \(s)"
            case .unsupported(let s): "Ikke støttet: \(s)"
            }
        }
    }

    public static func read(_ url: URL) throws -> Result {
        let data = try Data(contentsOf: url)
        return try read(data, baseURL: url.deletingLastPathComponent())
    }

    public static func read(_ data: Data, baseURL: URL? = nil) throws -> Result {
        var json: [String: Any]
        var bin: Data? = nil
        if data.count >= 12, data.prefix(4) == Data("glTF".utf8) {
            // GLB: header, JSON chunk, optional BIN chunk.
            func u32(_ o: Int) -> Int { Int(data.subdata(in: o..<(o + 4)).withUnsafeBytes { $0.load(as: UInt32.self).littleEndian }) }
            var o = 12
            guard let j = try? JSONSerialization.jsonObject(with: data.subdata(in: (o + 8)..<(o + 8 + u32(o)))) as? [String: Any] else { throw ImportError.notGLTF }
            json = j
            o += 8 + u32(o)
            if o + 8 <= data.count, u32(o + 4) == 0x004E4942 { bin = data.subdata(in: (o + 8)..<(o + 8 + u32(o))) }
        } else {
            guard let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw ImportError.notGLTF }
            json = j
        }
        // Buffers.
        let bufferDefs = json["buffers"] as? [[String: Any]] ?? []
        var buffers: [Data] = []
        for (i, b) in bufferDefs.enumerated() {
            if let uri = b["uri"] as? String {
                buffers.append(try load(uri: uri, baseURL: baseURL))
            } else if i == 0, let bin {
                buffers.append(bin)
            } else {
                throw ImportError.missingBuffer("buffer \(i)")
            }
        }
        let views = json["bufferViews"] as? [[String: Any]] ?? []
        let accessors = json["accessors"] as? [[String: Any]] ?? []
        func viewData(_ i: Int) -> Data? {
            guard views.indices.contains(i) else { return nil }
            let v = views[i]
            let b = v["buffer"] as? Int ?? 0, off = v["byteOffset"] as? Int ?? 0, len = v["byteLength"] as? Int ?? 0
            guard buffers.indices.contains(b), off + len <= buffers[b].count else { return nil }
            return buffers[b].subdata(in: off..<(off + len))
        }
        /// An accessor's elements as Doubles (components per element `n`).
        func floats(_ ai: Int) -> (values: [Double], n: Int)? {
            guard accessors.indices.contains(ai) else { return nil }
            let a = accessors[ai]
            let count = a["count"] as? Int ?? 0
            let n = ["SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4, "MAT4": 16][a["type"] as? String ?? ""] ?? 1
            let ct = a["componentType"] as? Int ?? 5126
            let normalized = a["normalized"] as? Bool ?? false
            guard let vi = a["bufferView"] as? Int, let d = viewData(vi) else { return (Array(repeating: 0, count: count * n), n) }
            let size = [5120: 1, 5121: 1, 5122: 2, 5123: 2, 5125: 4, 5126: 4][ct] ?? 4
            let stride = (views[vi]["byteStride"] as? Int) ?? size * n
            let base = a["byteOffset"] as? Int ?? 0
            var out: [Double] = []
            out.reserveCapacity(count * n)
            d.withUnsafeBytes { raw in
                for e in 0..<count {
                    for c in 0..<n {
                        let o = base + e * stride + c * size
                        guard o + size <= raw.count else { out.append(0); continue }
                        let v: Double
                        switch ct {
                        case 5126: v = Double(raw.loadUnaligned(fromByteOffset: o, as: Float.self))
                        case 5125: v = Double(raw.loadUnaligned(fromByteOffset: o, as: UInt32.self))
                        case 5123: let x = raw.loadUnaligned(fromByteOffset: o, as: UInt16.self); v = normalized ? Double(x) / 65535 : Double(x)
                        case 5122: let x = raw.loadUnaligned(fromByteOffset: o, as: Int16.self); v = normalized ? max(Double(x) / 32767, -1) : Double(x)
                        case 5121: let x = raw.loadUnaligned(fromByteOffset: o, as: UInt8.self); v = normalized ? Double(x) / 255 : Double(x)
                        default: let x = raw.loadUnaligned(fromByteOffset: o, as: Int8.self); v = normalized ? max(Double(x) / 127, -1) : Double(x)
                        }
                        out.append(v)
                    }
                }
            }
            return (out, n)
        }
        // Images and materials.
        let images = json["images"] as? [[String: Any]] ?? []
        let textures = json["textures"] as? [[String: Any]] ?? []
        func image(textureIndex: Int?) -> (Data, String)? {
            guard let ti = textureIndex, textures.indices.contains(ti), let ii = textures[ti]["source"] as? Int, images.indices.contains(ii) else { return nil }
            let img = images[ii]
            let mime = img["mimeType"] as? String ?? ""
            if let vi = img["bufferView"] as? Int, let d = viewData(vi) { return (d, mime.contains("png") ? "png" : "jpg") }
            if let uri = img["uri"] as? String, let d = try? load(uri: uri, baseURL: baseURL) {
                let ext = (uri.lowercased().hasSuffix(".png") || mime.contains("png")) ? "png" : "jpg"
                return (d, ext)
            }
            return nil
        }
        var materials: [ImportedMaterial] = []
        for (i, m) in (json["materials"] as? [[String: Any]] ?? []).enumerated() {
            let pbr = m["pbrMetallicRoughness"] as? [String: Any] ?? [:]
            let f = (pbr["baseColorFactor"] as? [Double]) ?? [1, 1, 1, 1]
            let img = image(textureIndex: (pbr["baseColorTexture"] as? [String: Any])?["index"] as? Int)
            let normal = image(textureIndex: (m["normalTexture"] as? [String: Any])?["index"] as? Int)
            var alpha = Float(f.count > 3 ? f[3] : 1)
            if (m["alphaMode"] as? String ?? "OPAQUE") == "OPAQUE" { alpha = 1 }
            // Transmissive glass (KHR_materials_transmission) reads as see-through.
            if let ext = m["extensions"] as? [String: Any], let tr = ext["KHR_materials_transmission"] as? [String: Any],
               (tr["transmissionFactor"] as? Double ?? 0) > 0.5 { alpha = min(alpha, 0.3) }
            materials.append(ImportedMaterial(name: m["name"] as? String ?? "Materiale \(i + 1)",
                                              color: SIMD4(Float(f[0]), Float(f[1]), Float(f[2]), alpha),
                                              roughness: Float(pbr["roughnessFactor"] as? Double ?? 1), metallic: Float(pbr["metallicFactor"] as? Double ?? 1),
                                              image: img?.0, imageExtension: img?.1 ?? "png", normalImage: normal?.0))
        }
        let defaultMaterial = materials.count
        var usesDefault = false
        // Nodes: walk the scene, accumulating transforms.
        let nodes = json["nodes"] as? [[String: Any]] ?? []
        let meshes = json["meshes"] as? [[String: Any]] ?? []
        func local(_ n: [String: Any]) -> simd_double4x4 {
            if let m = n["matrix"] as? [Double], m.count == 16 {
                return simd_double4x4(columns: (SIMD4(m[0], m[1], m[2], m[3]), SIMD4(m[4], m[5], m[6], m[7]), SIMD4(m[8], m[9], m[10], m[11]), SIMD4(m[12], m[13], m[14], m[15])))
            }
            let t = n["translation"] as? [Double] ?? [0, 0, 0]
            let r = n["rotation"] as? [Double] ?? [0, 0, 0, 1]
            let s = n["scale"] as? [Double] ?? [1, 1, 1]
            let q = simd_quatd(ix: r[0], iy: r[1], iz: r[2], r: r[3])
            var m = simd_double4x4(q)
            m.columns.0 *= s[0]; m.columns.1 *= s[1]; m.columns.2 *= s[2]
            m.columns.3 = SIMD4(t[0], t[1], t[2], 1)
            return m
        }
        var out = TriMesh()
        var visited = Set<Int>()
        func visit(_ ni: Int, _ parent: simd_double4x4) throws {
            guard nodes.indices.contains(ni), !visited.contains(ni) else { return }
            visited.insert(ni)
            let node = nodes[ni]
            let world = parent * local(node)
            let normalM = simd_transpose(simd_inverse(world))
            if let mi = node["mesh"] as? Int, meshes.indices.contains(mi) {
                for prim in meshes[mi]["primitives"] as? [[String: Any]] ?? [] {
                    let mode = prim["mode"] as? Int ?? 4
                    guard mode == 4 else { continue }   // triangles only
                    let attrs = prim["attributes"] as? [String: Int] ?? [:]
                    guard let pi = attrs["POSITION"], let pos = floats(pi) else { continue }
                    let vcount = pos.values.count / 3
                    let nrm = attrs["NORMAL"].flatMap(floats)
                    let uv = attrs["TEXCOORD_0"].flatMap(floats)
                    var idx: [UInt32]
                    if let ii = prim["indices"] as? Int, let ind = floats(ii) { idx = ind.values.map { UInt32($0) } } else { idx = (0..<UInt32(vcount)).map { $0 } }
                    var piece = TriMesh()
                    for v in 0..<vcount {
                        let p = world * SIMD4(pos.values[v * 3], pos.values[v * 3 + 1], pos.values[v * 3 + 2], 1)
                        piece.positions.append(Vec3(p.x * 1000, -p.z * 1000, p.y * 1000))
                        if let nrm, nrm.values.count >= (v + 1) * 3 {
                            let n = simd_normalize((normalM * SIMD4(nrm.values[v * 3], nrm.values[v * 3 + 1], nrm.values[v * 3 + 2], 0)).xyz)
                            piece.normals.append(Vec3(n.x, -n.z, n.y))
                        } else {
                            piece.normals.append(.zero)
                        }
                        if let uv, uv.values.count >= (v + 1) * 2 {
                            piece.uvs.append(Vec2(uv.values[v * 2], 1 - uv.values[v * 2 + 1]))   // to a bottom-left origin
                        }
                    }
                    // A mirroring transform flips the winding.
                    if simd_determinant(world) < 0 {
                        for t in stride(from: 0, to: idx.count - 2, by: 3) { idx.swapAt(t + 1, t + 2) }
                    }
                    piece.indices = idx.filter { Int($0) < vcount }
                    piece.indices = Array(piece.indices.prefix(piece.indices.count / 3 * 3))
                    if nrm == nil { piece.computeFlatNormals() }
                    if !piece.uvs.isEmpty && piece.uvs.count != vcount { piece.uvs = [] }
                    let mat = prim["material"] as? Int ?? defaultMaterial
                    if mat == defaultMaterial { usesDefault = true }
                    out.append(piece, slot: UInt8(min(mat, 255)))
                }
            }
            for c in node["children"] as? [Int] ?? [] { try visit(c, world) }
        }
        let scenes = json["scenes"] as? [[String: Any]] ?? []
        let sceneIndex = json["scene"] as? Int ?? 0
        let roots = scenes.indices.contains(sceneIndex) ? (scenes[sceneIndex]["nodes"] as? [Int] ?? []) : Array(nodes.indices)
        for r in roots { try visit(r, matrix_identity_double4x4) }
        guard !out.isEmpty else { throw ImportError.unsupported("ingen trekanter i modellen") }
        if usesDefault {
            materials.append(ImportedMaterial(name: "Standard", color: SIMD4(0.8, 0.8, 0.8, 1), roughness: 0.7, metallic: 0,
                                              image: nil, imageExtension: "png", normalImage: nil))
        }
        // Stand it on the floor, footprint centred on the origin.
        let b = out.bounds
        let shift = Vec3(-(b.min.x + b.max.x) / 2, -(b.min.y + b.max.y) / 2, -b.min.z)
        out = out.transformed(by: .translation(shift))
        return Result(mesh: out, materials: materials, size: b.max - b.min)
    }

    static func load(uri: String, baseURL: URL?) throws -> Data {
        if uri.hasPrefix("data:") {
            guard let comma = uri.firstIndex(of: ","), let d = Data(base64Encoded: String(uri[uri.index(after: comma)...])) else {
                throw ImportError.missingBuffer(String(uri.prefix(40)))
            }
            return d
        }
        guard let base = baseURL else { throw ImportError.missingBuffer(uri) }
        let path = uri.removingPercentEncoding ?? uri
        return try Data(contentsOf: base.appendingPathComponent(path))
    }
}

private extension SIMD4 where Scalar == Double {
    var xyz: SIMD3<Double> { SIMD3(x, y, z) }
}
