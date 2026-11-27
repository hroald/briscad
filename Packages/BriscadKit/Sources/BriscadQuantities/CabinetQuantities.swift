import BriscadCore
import BriscadGeometry
import BriscadParametric
import Foundation

public enum CabinetQuantities {
    public static func bill(for spec: CabinetSpec, name: String) -> BillOfMaterials {
        var bom = BillOfMaterials()
        for p in CabinetGenerator.panels(spec) {
            bom.parts.append(Part(name: p.name, material: p.material, thickness: p.thickness, width: p.width, length: p.length, quantity: 1,
                                  isSheet: true, notes: p.edgeBanding.isEmpty ? "" : "kantlist \(p.edgeBanding)", source: name))
        }
        for h in CabinetGenerator.hardware(spec) {
            bom.items.append(Item(name: h.name, unit: h.unit, quantity: h.quantity, source: name))
        }
        return bom
    }
}
