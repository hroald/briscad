import BriscadCore
import BriscadGeometry
import Foundation

/// Cut-list parts from the physical pieces an object's mesh is built of: every slat, tread and
/// rail at its own size, identical pieces counted together.
public enum MeshPartsCutList {
    /// "Spile 17" → "Spile".
    public static func baseName(_ name: String) -> String {
        guard let r = name.range(of: #" \d+$"#, options: .regularExpression) else { return name }
        return String(name[..<r.lowerBound])
    }

    /// Insulation and wind barrier boards are bought and counted whole.
    static func insulation(_ material: String) -> Bool { material.hasPrefix("Mineralull") || material.hasPrefix("XPS") || material.hasPrefix("Asfaltplate") }

    public static func parts(of mesh: TriMesh, source: String) -> [Part] {
        struct Key: Hashable { var name, material, note: String; var l, w, t: Int; var chamfer: Double }
        var order: [Key] = []
        var counts: [Key: Int] = [:]
        for p in mesh.parts {
            let k = Key(name: baseName(p.name), material: p.material, note: p.note, l: Int(p.length.rounded()), w: Int(p.width.rounded()),
                        t: Int(p.thickness.rounded()), chamfer: p.chamfer)
            if counts[k] == nil { order.append(k) }
            counts[k, default: 0] += 1
        }
        return order.map { k in
            Part(name: k.name, material: k.material.isEmpty ? k.name : k.material, thickness: Double(k.t), width: Double(k.w), length: Double(k.l),
                 quantity: counts[k] ?? 1, isSheet: k.material.hasPrefix("Kryssfiner") || insulation(k.material), isStockSheet: insulation(k.material), notes: [k.chamfer > 0 ? "fas \(String(format: "%g", k.chamfer)) mm på langkanter" : "", k.note].filter { !$0.isEmpty }.joined(separator: "; "), source: source)
        }
    }
}
