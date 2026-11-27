import BriscadCore
import BriscadModel
import Foundation

/// Material cost from the model's price list: linear parts per metre, sheet parts per m²,
/// items per unit. The first price entry whose text occurs in the material or name wins.
public enum CostEstimate {
    public struct Line: Sendable, Equatable {
        public var description: String
        public var source: String
        public var quantity: Double
        public var unit: String
        public var unitPrice: Double?
        public var total: Double { (unitPrice ?? 0) * quantity }
    }

    public struct Result: Sendable {
        public var lines: [Line]
        public var total: Double { lines.reduce(0) { $0 + $1.total } }
        public var unpriced: Int { lines.filter { $0.unitPrice == nil }.count }
    }

    public static func price(for text: String, in prices: [PriceEntry]) -> Double? {
        let t = text.lowercased()
        return prices.first { !$0.match.isEmpty && t.contains($0.match.lowercased()) }?.price
    }

    public static func estimate(_ bill: BillOfMaterials, prices: [PriceEntry]) -> Result {
        var lines: [Line] = []
        for p in bill.mergedParts {
            let qty: Double, unit: String
            if p.isSheet {
                qty = p.width * p.length / 1_000_000 * Double(p.quantity); unit = "m²"
            } else {
                qty = p.length / 1000 * Double(p.quantity); unit = "m"
            }
            lines.append(Line(description: "\(p.name) – \(p.material)", source: p.source, quantity: qty, unit: unit,
                              unitPrice: price(for: p.material + " " + p.name, in: prices)))
        }
        for i in bill.mergedItems {
            lines.append(Line(description: i.name, source: i.source, quantity: i.quantity, unit: i.unit, unitPrice: price(for: i.name, in: prices)))
        }
        return Result(lines: lines)
    }

    public static func estimate(_ model: Model) -> Result {
        estimate(ModelQuantities.bill(for: model), prices: model.settings.prices)
    }
}
