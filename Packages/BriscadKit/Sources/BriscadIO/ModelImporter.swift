import BriscadCore
import BriscadGeometry
import BriscadModel
import Foundation

/// Puts an imported 3D model (furniture, a lamp) into a document: its textures as assets, a
/// material per glTF material, and one mesh entity standing on `at`, turned to `facing`
/// radians about z, optionally on a tag.
public enum ModelImporter {
    @discardableResult
    /// `materialKey` names the materials and textures (default: the name), so several copies
    /// of one model can share them.
    public static func insert(_ r: GLTFImporter.Result, name: String, at: Vec3, facing: Double = 0, tag: UUID? = nil,
                              materialKey: String? = nil, into b: inout TransactionBuilder) -> EntityID {
        let key = (materialKey ?? name).lowercased().map { $0.isLetter || $0.isNumber ? String($0) : "-" }.joined()
        var slotMaterials: [Int: String] = [:]
        let hasUV = r.mesh.uvs.count == r.mesh.positions.count
        for (i, m) in r.materials.enumerated() {
            let id = "imp-\(key)-\(i)"
            var asset: String? = nil
            if let img = m.image {
                asset = "\(id).\(m.imageExtension)"
                b.setAsset(asset!, img)
            }
            var mat = Material(id: id, name: "\(materialKey ?? name): \(m.name)", color: m.color, pattern: .plain, scale: 1000, imageAsset: asset)
            // Converted library files (3ds Max via FBX/OBJ) often arrive with every material
            // fully metallic: keep metal only where the name says so, polished; the rest dielectric.
            let lname = m.name.lowercased()
            let metalWords = ["metal", "chrome", "krom", "steel", "stål", "copper", "kobber", "brass", "messing", "alu", "silver", "sølv", "gold", "gull", "iron", "jern", "nickel", "zinc", "tin"]
            let looksMetal = metalWords.contains { lname.contains($0) }
            mat.metallic = looksMetal ? max(m.metallic, 0.9) : (m.metallic > 0.5 ? 0 : m.metallic)
            mat.roughness = looksMetal ? min(m.roughness, 0.3) : (m.metallic > 0.5 ? max(0.45, min(m.roughness, 0.7)) : m.roughness)
            mat.uvMapped = asset != nil && hasUV ? true : nil
            if let n = m.normalImage {
                mat.normalAsset = "\(id)-normal.png"
                b.setAsset(mat.normalAsset!, n)
            }
            b.modifySettings { s in
                s.customMaterials.removeAll { $0.id == id }
                s.customMaterials.append(mat)
            }
            slotMaterials[i] = id
        }
        var e = Entity(name: name, transform: .translation(at) * .rotation(angle: facing, axis: .unitZ), content: .mesh(r.mesh))
        e.materials = slotMaterials
        e.tag = tag
        b.insert(e)
        return e.id
    }
}
