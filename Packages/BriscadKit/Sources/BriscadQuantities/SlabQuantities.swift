import BriscadCore
import BriscadGeometry
import BriscadParametric
import Foundation

public enum SlabQuantities {
    public static func bill(for spec: SlabSpec, name: String) -> BillOfMaterials {
        var bom = BillOfMaterials()
        let poly = spec.polygon
        let area = poly.area / 1_000_000
        let (lo, hi) = poly.bounds
        let size = hi - lo
        switch spec.construction {
        case .joists:
            // Joists span the short direction at c/c 600, boards on top, gypsum below.
            let span = min(size.x, size.y), run = max(size.x, size.y)
            let count = Int((run / 600).rounded(.down)) + 1
            bom.parts.append(Part(name: "Bjelke", material: "Konstruksjonsvirke C24 48×198", thickness: 48, width: 198, length: span, quantity: count,
                                  notes: "c/c 600, spenn \(Int(span)) mm", source: name))
            bom.parts.append(Part(name: "Kantbjelke", material: "Konstruksjonsvirke C24 48×198", thickness: 48, width: 198, length: run, quantity: 2, source: name))
            let boards = (area / (0.62 * 2.42) * 1.05).rounded(.up)
            bom.parts.append(Part(name: "Gulvsponplate 22 mm", material: "Sponplate 22 mm 620×2420", thickness: 22, width: 620, length: 2420, quantity: Int(boards), isSheet: true, isStockSheet: true, source: name))
            bom.items.append(Item(name: "Mineralull 200 mm (570 mm bredde)", unit: "stk", quantity: (area / (0.57 * 1.2) * 1.05).rounded(.up), source: name))
            bom.items.append(Item(name: "Gulvskruer 4,2×55", unit: "stk", quantity: (area * 25).rounded(.up), source: name))
            bom.items.append(Item(name: "Bjelkesko / beslag", unit: "stk", quantity: Double(count * 2), source: name))
        case .finish:
            bom.items.append(Item(name: "Gulvbelegg \(spec.finishName ?? "")", unit: "m²", quantity: (area * 1.08 * 10).rounded(.up) / 10,
                                  notes: String(format: "%.2f m² netto + 8 %% kapp", area), source: name))
            bom.items.append(Item(name: "Underlag / trinnlydmatte", unit: "m²", quantity: (area * 1.05 * 10).rounded(.up) / 10, source: name))
        case .worktop:
            // One worktop blank per piece; the cut-outs are noted for the supplier.
            bom.parts.append(Part(name: "Benkeplate", material: "Benkeplate \(Int(spec.thickness)) mm", thickness: spec.thickness, width: min(size.x, size.y), length: max(size.x, size.y), quantity: 1,
                                  isSheet: true, notes: spec.holes.isEmpty ? "" : "\(spec.holes.count) utsparing(er)", source: name))
        case .concrete:
            bom.items.append(Item(name: "Betong B30", unit: "m³", quantity: (area * spec.thickness / 1000 * 1.05 * 100).rounded() / 100, source: name))
            bom.items.append(Item(name: "Armeringsnett K131", unit: "m²", quantity: (area * 1.15).rounded(.up), source: name))
            bom.items.append(Item(name: "EPS 200 mm under plate", unit: "m²", quantity: (area * 1.05).rounded(.up), source: name))
            bom.items.append(Item(name: "Radonsperre", unit: "m²", quantity: (area * 1.1).rounded(.up), source: name))
        }
        return bom
    }
}
