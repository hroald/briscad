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
                // The pieces the stair is built of, each at its own size; landing framing and
                // the like (not in the mesh) from the stair's own bill.
                var b = StairQuantities.bill(for: stair, name: e.name)
                let pieces = MeshPartsCutList.parts(of: e.content.mesh() ?? TriMesh(), source: e.name)
                if !pieces.isEmpty {
                    let modelled = Set(pieces.map(\.name))
                    b.parts = b.parts.filter { p in !modelled.contains(p.name) && !["Inntrinn", "Opptrinn", "Svingtrinn", "Håndløper", "Stolpe", "Hovedstolpe", "Spiler", "Spile"].contains(p.name) && !p.name.hasPrefix("Vange") } + pieces
                }
                bom.append(b)
            } else if let slab = e.content.slab {
                bom.append(SlabQuantities.bill(for: slab, name: e.name))
            } else if let cabinet = e.content.cabinet {
                bom.append(CabinetQuantities.bill(for: cabinet, name: e.name))
            } else if let railing = e.content.railing {
                var b = RailingQuantities.bill(for: railing, name: e.name)
                let pieces = MeshPartsCutList.parts(of: e.content.mesh() ?? TriMesh(), source: e.name)
                // Hidden battens and the like (not in the mesh) stay from the railing's own bill.
                if !pieces.isEmpty { b.parts = b.parts.filter { !["Spile", "Håndlist", "Rekkverksstolpe", "Bunnlist", "Liggende stag"].contains($0.name) } + pieces }
                bom.append(b)
            } else if let skirting = e.content.skirting {
                bom.append(SkirtingQuantities.bill(for: skirting, name: e.name))
            } else if let roof = e.content.roof, e.materialID(slot: 1).hasPrefix("spilepanel") {
                // A ceiling lining of slat panels: sheets of 0.6 × 2.4 m, 10 % offcut.
                let span = roof.ridgeAlongX ? roof.size.y : roof.size.x, len = roof.ridgeAlongX ? roof.size.x : roof.size.y
                let area = span * len / cos(roof.pitch * .pi / 180) / 1_000_000
                var b = BillOfMaterials()
                let name = MaterialLibrary.material(e.materialID(slot: 1))?.name ?? "Spilepanel"
                b.items.append(Item(name: "\(name) 12×600×2400", unit: "plater", quantity: (area * 1.1 / 1.44).rounded(.up),
                                    notes: String(format: "%.1f m² himling", area), source: e.name))
                b.items.append(Item(name: "Lekter 23×48 c/c 600 for spilepanel", unit: "m", quantity: (area / 0.6 * 1.05).rounded(.up), source: e.name))
                bom.append(b)
            } else if let roof = e.content.roof, roof.rainwater != nil {
                let q = RoofGenerator.rainwaterQuantities(roof)
                var b = BillOfMaterials()
                b.items.append(Item(name: "Takrenne 125 mm", unit: "m", quantity: (q.gutter / 100).rounded(.up) / 10, source: e.name))
                b.items.append(Item(name: "Nedløpsrør 75 mm", unit: "m", quantity: (q.downpipeLength / 100).rounded(.up) / 10, notes: "\(q.downpipes) nedløp", source: e.name))
                b.items.append(Item(name: "Rennekroker", unit: "stk", quantity: (q.gutter / 600).rounded(.up), source: e.name))
                b.items.append(Item(name: "Nedløpsbend / svanehals", unit: "sett", quantity: Double(q.downpipes), source: e.name))
                bom.append(b)
            } else if let s = e.content.equipment {
                var b = BillOfMaterials()
                var name = s.kind.title
                if let f = s.airflow { name += " \(Int(f)) m³/h" }
                if let v = s.volume { name += " \(Int(v)) L" }
                b.items.append(Item(name: name, unit: "stk", quantity: 1, source: e.name))
                bom.append(b)
            } else if let d = e.content.duct {
                var b = BillOfMaterials()
                b.items.append(Item(name: "Spirokanal Ø\(Int(d.diameter))\(d.system.isInsulated ? " isolert" : "")", unit: "m", quantity: (d.length / 100).rounded(.up) / 10,
                                    notes: d.system.title, source: e.name))
                if d.bends > 0 { b.items.append(Item(name: "Bend 90° Ø\(Int(d.diameter))", unit: "stk", quantity: Double(d.bends), source: e.name)) }
                bom.append(b)
            } else if let c = e.content.cable {
                var b = BillOfMaterials()
                b.items.append(Item(name: "Kabel \(c.cable) i trekkerør Ø\(Int(c.conduitDiameter))", unit: "m", quantity: (c.length / 100).rounded(.up) / 10,
                                    notes: "\(c.circuit), \(c.role.title.lowercased())", source: e.name))
                bom.append(b)
            } else if let d = e.content.electricalDevice {
                var b = BillOfMaterials()
                b.items.append(Item(name: d.title, unit: "stk", quantity: 1, notes: d.controls.joined(separator: ", "), source: e.name))
                bom.append(b)
            } else if let f = e.content.light {
                var b = BillOfMaterials()
                b.items.append(Item(name: "\(f.title) \(Int(f.lumens)) lm \(Int(f.kelvin)) K", unit: "stk", quantity: 1, source: e.name))
                bom.append(b)
            } else if let t = e.content.airTerminal {
                var b = BillOfMaterials()
                b.items.append(Item(name: "\(t.title) Ø\(Int(t.diameter))", unit: "stk", quantity: 1, notes: "\(Int(t.airflow)) m³/h", source: e.name))
                bom.append(b)
            } else if let s = e.content.sanitary {
                var b = BillOfMaterials()
                let name: String
                switch s.kind {
                case .toilet: name = "Vegghengt toalett med innebygd sisterne"
                case .washbasin: name = s.isVanity ? "Baderomsinnredning \(Int(s.width)) med servant og armatur" : "Servant \(Int(s.width)) med armatur"
                case .bathtub: name = "Badekar \(Int(s.width)) × \(Int(s.depth)) med armatur"
                case .shower: name = "Dusjsett med sluk, \(Int(s.width)) × \(Int(s.depth))"
                }
                b.items.append(Item(name: name, unit: "stk", quantity: 1, source: e.name))
                if let (a, c) = s.screenLine {
                    b.items.append(Item(name: "Dusjvegg herdet glass 8 mm med dør, \(Int(a.distance(to: c).rounded())) × 2000", unit: "stk", quantity: 1, source: e.name))
                }
                bom.append(b)
            } else if let s = e.content.tray {
                // Every piece at its cut size from the tray's own parts, plus the rubber bumpers.
                var b = BillOfMaterials()
                b.parts = MeshPartsCutList.parts(of: TrayGenerator.mesh(s), source: e.name)
                b.items.append(Item(name: "Gummiknott Ø\(Int(s.bumperDiameter)) selvklebende", unit: "stk", quantity: Double(s.bumpers.count), source: e.name))
                bom.append(b)
            } else if let s = e.content.shelving {
                var b = BillOfMaterials()
                b.parts.append(Part(name: "Hyllestolpe", material: s.material, thickness: s.uprightDepth, width: s.uprightWidth, length: s.height,
                                    quantity: s.uprights.count, source: e.name))
                b.parts.append(Part(name: "Hylle", material: s.material, thickness: s.shelfThickness, width: s.depth - s.uprightDepth, length: s.length,
                                    quantity: s.shelfTops.count, notes: "avrundet forkant", source: e.name))
                b.items.append(Item(name: "Skjulte hyllebeslag", unit: "stk", quantity: Double(s.uprights.count * s.shelfTops.count), source: e.name))
                b.items.append(Item(name: "Veggskruer/plugger", unit: "stk", quantity: Double(s.uprights.count * 4), source: e.name))
                bom.append(b)
            } else if let finish = e.content.wallFinish {
                var b = BillOfMaterials()
                b.items.append(Item(name: "Veggkledning \(finish.finishName ?? "")", unit: "m²", quantity: (finish.area * 1.1 * 10).rounded(.up) / 10,
                                    notes: String(format: "%.2f m² netto + 10 %% kapp, %.0f mm høyt", finish.area, finish.height), source: e.name))
                bom.append(b)
            } else if case .mesh(let mesh) = e.content, !mesh.parts.isEmpty {
                // A modelled object built of named pieces (a bread board, a box): each piece at
                // its cut size.
                var b = BillOfMaterials()
                b.parts = MeshPartsCutList.parts(of: mesh, source: e.name)
                bom.append(b)
            }
        }
        return bom
    }

    public struct Summary: Sendable {
        public var bill: BillOfMaterials
        public var linear: [LinearNesting.Result]
        public var sheets: [SheetNesting.Result]
    }

    /// Stock sheet size for a material to be cut: melamine and MDF boards come 2070 × 2800,
    /// plywood/HDF 1220 × 2440, worktops as 600/900 × 4100 lengths.
    public static func stockSheet(for material: String) -> (width: Double, height: Double) {
        let m = material.lowercased()
        if m.contains("melamin") || m.contains("mdf") { return (2070, 2800) }
        if m.contains("benkeplate") { return (600, 4100) }
        if m.contains("skuffe") { return (1220, 2440) }
        return (1220, 2440)
    }

    /// Bill plus nesting per material.
    public static func summary(for model: Model) -> Summary {
        let bom = bill(for: model)
        let linearMaterials = Array(Set(bom.parts.filter { !$0.isSheet }.map(\.material))).sorted()
        let sheetMaterials = Array(Set(bom.parts.filter { $0.isSheet }.map(\.material))).sorted()
        let linear = linearMaterials.map { LinearNesting.nest(bom.mergedParts, material: $0) }
        let sheets = sheetMaterials.map { m -> SheetNesting.Result in
            let mine = bom.mergedParts.filter { $0.material == m && $0.isSheet }
            if mine.allSatisfy(\.isStockSheet), let first = mine.first {
                // Whole boards: one placement per sheet, nothing to nest.
                let count = mine.reduce(0) { $0 + $1.quantity }
                let sheet = SheetNesting.Sheet(width: first.width, height: first.length,
                                               placements: [SheetNesting.Placement(partName: first.name, x: 0, y: 0, width: first.width, height: first.length)])
                return SheetNesting.Result(material: m, sheets: Array(repeating: sheet, count: count))
            }
            let (w, h) = stockSheet(for: m)
            return SheetNesting.nest(mine, material: m, sheetWidth: w, sheetHeight: h)
        }
        return Summary(bill: bom, linear: linear, sheets: sheets)
    }
}
