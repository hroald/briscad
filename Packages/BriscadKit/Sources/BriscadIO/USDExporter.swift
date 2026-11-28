import BriscadCore
import BriscadGeometry
import BriscadModel
import Foundation

/// Writes USD: `.usda` text, or `.usdz` (an uncompressed zip whose entries start on
/// 64-byte boundaries, as the USDZ specification requires). Metres, Y up.
public enum USDExporter {
    public static func usda(for model: Model) -> String {
        var out = """
        #usda 1.0
        (
            defaultPrim = "Briscad"
            metersPerUnit = 1
            upAxis = "Y"
        )

        def Xform "Briscad"
        {

        """
        var used = Set<String>()
        for e in model.drawableEntities where model.isVisible(e.id) {
            guard let mesh = e.localMesh(), !mesh.isEmpty else { continue }
            let world = model.worldTransform(of: e.id)
            var name = e.name.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? Character($0) : "_" }.reduce(into: "") { $0.append($1) }
            if name.isEmpty || name.first!.isNumber { name = "m_" + name }
            var unique = name, k = 1
            while used.contains(unique) { k += 1; unique = "\(name)_\(k)" }
            used.insert(unique)
            let color = e.displayColor ?? SIMD4<Float>(0.9, 0.9, 0.88, 1)
            func f(_ v: Double) -> String { String(format: "%.4f", v) }
            var points: [String] = [], normals: [String] = []
            for i in mesh.positions.indices {
                let p = world.apply(toPoint: mesh.positions[i]) / 1000
                let n = world.apply(toNormal: mesh.normals[i])
                points.append("(\(f(p.x)), \(f(p.z)), \(f(-p.y)))")
                normals.append("(\(f(n.x)), \(f(n.z)), \(f(-n.y)))")
            }
            let counts = Array(repeating: "3", count: mesh.triangleCount).joined(separator: ", ")
            let indices = mesh.indices.map(String.init).joined(separator: ", ")
            out += """
                def Mesh "\(unique)"
                {
                    int[] faceVertexCounts = [\(counts)]
                    int[] faceVertexIndices = [\(indices)]
                    point3f[] points = [\(points.joined(separator: ", "))]
                    normal3f[] normals = [\(normals.joined(separator: ", "))] (
                        interpolation = "vertex"
                    )
                    color3f[] primvars:displayColor = [(\(f(Double(color.x))), \(f(Double(color.y))), \(f(Double(color.z))))]
                    uniform token subdivisionScheme = "none"
                }

            """
        }
        out += "}\n"
        return out
    }

    public static func write(_ model: Model, to url: URL) throws {
        let text = usda(for: model)
        switch url.pathExtension.lowercased() {
        case "usda":
            try text.data(using: .utf8)!.write(to: url)
        case "usdz":
            try ZipWriter.write(entries: [("model.usda", text.data(using: .utf8)!)], to: url, alignment: 64)
        default:
            throw CocoaError(.fileWriteUnsupportedScheme)
        }
    }
}

/// Minimal zip writer (stored entries, optional data alignment), enough for USDZ.
public enum ZipWriter {
    public static func write(entries: [(name: String, data: Data)], to url: URL, alignment: Int) throws {
        var file = Data()
        var central = Data()
        func le16(_ v: Int) -> Data { var x = UInt16(v).littleEndian; return Data(bytes: &x, count: 2) }
        func le32(_ v: UInt32) -> Data { var x = v.littleEndian; return Data(bytes: &x, count: 4) }
        for (name, data) in entries {
            let nameData = name.data(using: .utf8)!
            let crc = crc32(data)
            // Pad the local header's extra field so the data starts aligned.
            let headerSize = 30 + nameData.count
            let dataStart = file.count + headerSize
            let pad = (alignment - dataStart % alignment) % alignment
            let extra = Data(repeating: 0, count: pad)
            let offset = UInt32(file.count)
            var local = Data()
            local += le32(0x04034b50); local += le16(20); local += le16(0); local += le16(0)
            local += le16(0); local += le16(0)                        // time, date
            local += le32(crc); local += le32(UInt32(data.count)); local += le32(UInt32(data.count))
            local += le16(nameData.count); local += le16(extra.count)
            local += nameData; local += extra
            file += local
            file += data
            var c = Data()
            c += le32(0x02014b50); c += le16(20); c += le16(20); c += le16(0); c += le16(0)
            c += le16(0); c += le16(0)
            c += le32(crc); c += le32(UInt32(data.count)); c += le32(UInt32(data.count))
            c += le16(nameData.count); c += le16(extra.count); c += le16(0); c += le16(0); c += le16(0)
            c += le32(0); c += le32(offset)
            c += nameData; c += extra
            central += c
        }
        let centralOffset = UInt32(file.count)
        file += central
        var end = Data()
        end += le32(0x06054b50); end += le16(0); end += le16(0)
        end += le16(entries.count); end += le16(entries.count)
        end += le32(UInt32(central.count)); end += le32(centralOffset); end += le16(0)
        file += end
        try file.write(to: url)
    }

    static func crc32(_ data: Data) -> UInt32 {
        var table = [UInt32](repeating: 0, count: 256)
        for i in 0..<256 {
            var c = UInt32(i)
            for _ in 0..<8 { c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1 }
            table[i] = c
        }
        var crc: UInt32 = 0xFFFFFFFF
        for b in data { crc = table[Int((crc ^ UInt32(b)) & 0xFF)] ^ (crc >> 8) }
        return crc ^ 0xFFFFFFFF
    }
}
