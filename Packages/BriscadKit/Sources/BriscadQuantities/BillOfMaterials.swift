import BriscadCore
import Foundation

/// A piece to be cut: lumber, sheet or board. Dimensions in mm.
public struct Part: Sendable, Equatable, Identifiable {
    public var id: String
    public var name: String
    public var material: String
    public var thickness: Double
    public var width: Double
    public var length: Double
    public var quantity: Int
    /// Sheet goods are nested in 2D, linear stock in 1D.
    public var isSheet: Bool
    /// A whole stock sheet (cladding board) rather than a piece to be cut from one.
    public var isStockSheet: Bool
    public var notes: String
    public var source: String

    public init(id: String = UUID().uuidString, name: String, material: String, thickness: Double, width: Double, length: Double,
                quantity: Int, isSheet: Bool = false, isStockSheet: Bool = false, notes: String = "", source: String) {
        self.id = id
        self.name = name
        self.material = material
        self.thickness = thickness
        self.width = width
        self.length = length
        self.quantity = quantity
        self.isSheet = isSheet
        self.isStockSheet = isStockSheet
        self.notes = notes
        self.source = source
    }

    public var dimensionString: String {
        "\(Int(thickness)) × \(Int(width)) × \(Int(length.rounded()))"
    }
}

/// Consumables and hardware counted rather than cut.
public struct Item: Sendable, Equatable, Identifiable {
    public var id: String
    public var name: String
    public var unit: String
    public var quantity: Double
    public var notes: String
    public var source: String

    public init(id: String = UUID().uuidString, name: String, unit: String, quantity: Double, notes: String = "", source: String) {
        self.id = id
        self.name = name
        self.unit = unit
        self.quantity = quantity
        self.notes = notes
        self.source = source
    }
}

public struct BillOfMaterials: Sendable, Equatable {
    public var parts: [Part] = []
    public var items: [Item] = []

    public init(parts: [Part] = [], items: [Item] = []) {
        self.parts = parts
        self.items = items
    }

    public mutating func append(_ other: BillOfMaterials) {
        parts += other.parts
        items += other.items
    }

    public var isEmpty: Bool { parts.isEmpty && items.isEmpty }

    /// Parts merged by identical name, material and dimensions.
    public var mergedParts: [Part] {
        var out: [Part] = []
        for p in parts {
            if let i = out.firstIndex(where: { $0.name == p.name && $0.material == p.material && $0.thickness == p.thickness && $0.width == p.width && abs($0.length - p.length) < 0.5 && $0.source == p.source }) {
                out[i].quantity += p.quantity
            } else {
                out.append(p)
            }
        }
        return out
    }

    public var mergedItems: [Item] {
        var out: [Item] = []
        for it in items {
            if let i = out.firstIndex(where: { $0.name == it.name && $0.unit == it.unit && $0.source == it.source }) {
                out[i].quantity += it.quantity
            } else {
                out.append(it)
            }
        }
        return out
    }

    /// Semicolon-separated CSV (Excel in Norway expects `;`).
    public func csv() -> String {
        var lines = ["Type;Kilde;Navn;Materiale;Tykkelse (mm);Bredde (mm);Lengde (mm);Antall;Enhet;Merknad"]
        for p in mergedParts {
            lines.append(["Del", p.source, p.name, p.material, "\(Int(p.thickness))", "\(Int(p.width))", "\(Int(p.length.rounded()))", "\(p.quantity)", "stk", p.notes].joined(separator: ";"))
        }
        for i in mergedItems {
            lines.append(["Vare", i.source, i.name, "", "", "", "", String(format: "%.1f", i.quantity), i.unit, i.notes].joined(separator: ";"))
        }
        return lines.joined(separator: "\n")
    }
}
