import BriscadCore
import CryptoKit
import Foundation

/// Large meshes (imported models) are written as binary files beside model.json, one per
/// distinct mesh: nine copies of a chair are stored once. The encoder collects them here;
/// the decoder reads them back from here.
public final class MeshBlobStore: @unchecked Sendable {
    public var blobs: [String: Data] = [:]
    public init(blobs: [String: Data] = [:]) { self.blobs = blobs }
    public static let key = CodingUserInfoKey(rawValue: "briscad.meshBlobStore")!

    /// Binary layout: "BMSH", version 2, vertex count, uv count, index count, slot count (UInt32
    /// LE), then positions and normals (Float32 × 3 per vertex), uvs (Float32 × 2), indices
    /// (UInt32), material slots (UInt8 per triangle).
    static func serialize(_ m: TriMesh) -> Data {
        var d = Data("BMSH".utf8)
        func u32(_ v: Int) { var x = UInt32(v).littleEndian; d.append(Data(bytes: &x, count: 4)) }
        u32(2); u32(m.positions.count); u32(m.uvs.count); u32(m.indices.count); u32(m.slots.count)
        var f: [Float] = []
        f.reserveCapacity(m.positions.count * 6 + m.uvs.count * 2)
        for p in m.positions { f += [Float(p.x), Float(p.y), Float(p.z)] }
        for n in m.normals { f += [Float(n.x), Float(n.y), Float(n.z)] }
        for u in m.uvs { f += [Float(u.x), Float(u.y)] }
        f.withUnsafeBytes { d.append(contentsOf: $0) }
        m.indices.withUnsafeBytes { d.append(contentsOf: $0) }
        d.append(contentsOf: m.slots)
        return d
    }

    static func deserialize(_ d: Data) -> (positions: [Vec3], normals: [Vec3], uvs: [Vec2], indices: [UInt32], slots: [UInt8])? {
        guard d.count >= 20, d.prefix(4) == Data("BMSH".utf8) else { return nil }
        return d.withUnsafeBytes { raw -> (positions: [Vec3], normals: [Vec3], uvs: [Vec2], indices: [UInt32], slots: [UInt8])? in
            func u32(_ o: Int) -> Int { Int(UInt32(littleEndian: raw.loadUnaligned(fromByteOffset: o, as: UInt32.self))) }
            let version = u32(4)
            let nv = u32(8), nu = u32(12), ni = u32(16), ns = version >= 2 ? u32(20) : 0
            var o = version >= 2 ? 24 : 20
            guard d.count >= o + (nv * 6 + nu * 2 + ni) * 4 + ns else { return nil }
            func f(_ k: Int) -> Double { Double(raw.loadUnaligned(fromByteOffset: o + k * 4, as: Float.self)) }
            let pos = (0..<nv).map { Vec3(f($0 * 3), f($0 * 3 + 1), f($0 * 3 + 2)) }
            o += nv * 12
            let nrm = (0..<nv).map { Vec3(f($0 * 3), f($0 * 3 + 1), f($0 * 3 + 2)) }
            o += nv * 12
            let uv = (0..<nu).map { Vec2(f($0 * 2), f($0 * 2 + 1)) }
            o += nu * 8
            let idx = (0..<ni).map { UInt32(littleEndian: raw.loadUnaligned(fromByteOffset: o + $0 * 4, as: UInt32.self)) }
            o += ni * 4
            let slots = (0..<ns).map { raw.load(fromByteOffset: o + $0, as: UInt8.self) }
            return (pos, nrm, uv, idx, slots)
        }
    }

    /// Stores a mesh's geometry, returning its file name (by content hash).
    func put(_ m: TriMesh) -> String {
        let data = MeshBlobStore.serialize(m)
        let hash = SHA256.hash(data: data).prefix(12).map { String(format: "%02x", $0) }.joined()
        let name = "mesh-\(hash).bin"
        if blobs[name] == nil { blobs[name] = data }
        return name
    }
}
