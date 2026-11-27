import BriscadCore
import BriscadGeometry
import BriscadModel
import BriscadParametric
import Foundation

/// Bill of materials for a whole model.
public enum ModelQuantities {
    public static func bill(for model: Model) -> BillOfMaterials {
        var bom = BillOfMaterials()
        for e in model.allEntities {
            if let wall = e.content.wall {
                bom.append(WallQuantities.bill(for: wall, name: e.name))
            } else if let stair = e.content.stair {
                bom.append(StairQuantities.bill(for: stair, name: e.name))
            } else if let slab = e.content.slab {
                bom.append(SlabQuantities.bill(for: slab, name: e.name))
            } else if let cabinet = e.content.cabinet {
                bom.append(CabinetQuantities.bill(for: cabinet, name: e.name))
            }
        }
        return bom
    }

    public struct Summary: Sendable {
        public var bill: BillOfMaterials
        public var linear: [LinearNesting.Result]
        public var sheets: [SheetNesting.Result]
    }

    /// Bill plus nesting per material.
    public static func summary(for model: Model) -> Summary {
        let bom = bill(for: model)
        let linearMaterials = Array(Set(bom.parts.filter { !$0.isSheet }.map(\.material))).sorted()
        let sheetMaterials = Array(Set(bom.parts.filter { $0.isSheet }.map(\.material))).sorted()
        let linear = linearMaterials.map { LinearNesting.nest(bom.mergedParts, material: $0) }
        let sheets = sheetMaterials.map { m -> SheetNesting.Result in
            let sample = bom.parts.first { $0.material == m && $0.isSheet }
            return SheetNesting.nest(bom.mergedParts, material: m, sheetWidth: sample?.width ?? 1200, sheetHeight: sample?.length ?? 2400)
        }
        return Summary(bill: bom, linear: linear, sheets: sheets)
    }
}
