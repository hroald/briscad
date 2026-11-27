import BriscadCore
import CoreGraphics
import Foundation
import ImageIO

/// Turns an image file, or a downloaded scan folder (Quixel Megascans / Fab, Poly Haven,
/// ambientCG …), into a document material: the colour map is copied into the document,
/// the tile size read from the scan's metadata where it says so (2 m otherwise), and the
/// average colour kept for untextured display.
public enum TextureImport {
    public struct Result: Sendable {
        public var material: Material
        public var assetName: String
        public var data: Data
    }

    public enum Failure: Error, CustomStringConvertible {
        case noColourMap, unreadable
        public var description: String {
            switch self {
            case .noColourMap: "Fant ingen fargekart (albedo/basecolor/diffuse) i mappen."
            case .unreadable: "Bildet kunne ikke leses."
            }
        }
    }

    static let imageExtensions: Set<String> = ["jpg", "jpeg", "png", "tif", "tiff", "heic", "exr"]
    /// Name fragments that mark the colour map, best first.
    static let colourKeys = ["basecolor", "base_color", "albedo", "diffuse", "_col", "color", "_b."]
    static let notColour = ["normal", "rough", "displac", "height", "ao", "metal", "specular", "gloss", "cavity", "opacity", "bump", "_n.", "_r.", "_d."]

    /// The colour map in a folder (searched one level of subfolders deep).
    public static func colourMap(in folder: URL) -> URL? {
        let fm = FileManager.default
        var files: [URL] = []
        let top = (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        for f in top {
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: f.path, isDirectory: &isDir), isDir.boolValue {
                files += (try? fm.contentsOfDirectory(at: f, includingPropertiesForKeys: nil)) ?? []
            } else {
                files.append(f)
            }
        }
        let images = files.filter { imageExtensions.contains($0.pathExtension.lowercased()) && $0.pathExtension.lowercased() != "exr" }
        for key in colourKeys {
            let hits = images.filter { let n = $0.lastPathComponent.lowercased(); return n.contains(key) && !notColour.contains { n.contains($0) } }
            // Prefer moderate resolutions: 2K, then 1K, then 4K, then anything.
            for res in ["2k", "1k", "4k", ""] {
                if let f = hits.first(where: { res.isEmpty || $0.lastPathComponent.lowercased().contains(res) }) { return f }
            }
        }
        return images.count == 1 ? images[0] : nil
    }

    /// Physical tile size (mm) from a scan's JSON metadata, e.g. "2x2 m" or "physicalSize".
    public static func tileSize(in folder: URL) -> Double? {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        for f in files where f.pathExtension.lowercased() == "json" {
            guard let text = try? String(contentsOf: f, encoding: .utf8) else { continue }
            if let m = text.firstMatch(of: /(\d+(?:\.\d+)?)\s*[x×]\s*(\d+(?:\.\d+)?)\s*(m|cm)\b/), let v = Double(m.output.1) {
                return m.output.3 == "cm" ? v * 10 : v * 1000
            }
        }
        return nil
    }

    public static func load(_ url: URL, name: String? = nil, tileSize: Double? = nil, mirror: Bool = false) throws -> Result {
        var isDir: ObjCBool = false
        FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir)
        let file: URL
        var size = tileSize
        if isDir.boolValue {
            guard let f = colourMap(in: url) else { throw Failure.noColourMap }
            file = f
            size = size ?? self.tileSize(in: url)
        } else {
            file = url
        }
        let data = try Data(contentsOf: file)
        guard let colour = averageColour(data) else { throw Failure.unreadable }
        let title = name ?? prettyName(isDir.boolValue ? url.lastPathComponent : file.deletingPathExtension().lastPathComponent)
        let id = "img-" + UUID().uuidString.prefix(8).lowercased()
        let asset = "\(id).\(file.pathExtension.lowercased())"
        var material = Material(id: id, name: title, color: colour, scale: size ?? 2000, imageAsset: asset)
        if mirror { material.mirrorTiling = true }
        return Result(material: material, assetName: asset, data: data)
    }

    /// "strip_bond_oak_parquet_tiimfapv" → "Strip Bond Oak Parquet": drops a scan id suffix
    /// and resolution/map words, turns separators into spaces.
    public static func prettyName(_ raw: String) -> String {
        var words = raw.split(whereSeparator: { $0 == "_" || $0 == "-" || $0 == " " }).map(String.init)
        if let last = words.last, words.count > 1, last.count >= 7, last.allSatisfy({ $0.isLetter || $0.isNumber }), last == last.lowercased(),
           last.contains(where: { $0.isNumber }) || !["parquet", "planks", "marble", "tiles", "concrete", "plaster"].contains(last) {
            words.removeLast()
        }
        words.removeAll { ["2k", "1k", "4k", "8k", "basecolor", "albedo", "diffuse", "color"].contains($0.lowercased()) }
        return words.map { $0.prefix(1).uppercased() + $0.dropFirst().lowercased() }.joined(separator: " ")
    }

    /// Average colour of an image (drawn into a 1 × 1 bitmap).
    public static func averageColour(_ data: Data) -> SIMD4<Float>? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
              let thumb = CGImageSourceCreateThumbnailAtIndex(src, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 64] as CFDictionary)
        else { return nil }
        var px = [UInt8](repeating: 0, count: 4)
        guard let ctx = CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .medium
        ctx.draw(thumb, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return SIMD4(Float(px[0]) / 255, Float(px[1]) / 255, Float(px[2]) / 255, 1)
    }
}
