import BriscadCore
import BriscadGeometry
import BriscadParametric
import Foundation

/// How a wall is built: studs, plates, cladding per side, insulation.
public struct WallConstruction: Sendable, Equatable, Identifiable {
    public struct Sheet: Sendable, Equatable {
        public var name: String
        public var thickness: Double
        public var width: Double
        public var length: Double
        public var screwsPerSquareMetre: Double
        public init(name: String, thickness: Double, width: Double = 1200, length: Double = 2400, screwsPerSquareMetre: Double = 20) {
            self.name = name
            self.thickness = thickness
            self.width = width
            self.length = length
            self.screwsPerSquareMetre = screwsPerSquareMetre
        }
    }

    public var id: String
    public var name: String
    public var studWidth: Double
    public var studDepth: Double
    public var spacing: Double
    public var leftCladding: [Sheet]
    public var rightCladding: [Sheet]
    public var insulation: String?
    public var insulationBattWidth: Double

    public init(id: String, name: String, studWidth: Double = 48, studDepth: Double = 98, spacing: Double = 600,
                leftCladding: [Sheet], rightCladding: [Sheet], insulation: String? = nil, insulationBattWidth: Double = 570) {
        self.id = id
        self.name = name
        self.studWidth = studWidth
        self.studDepth = studDepth
        self.spacing = spacing
        self.leftCladding = leftCladding
        self.rightCladding = rightCladding
        self.insulation = insulation
        self.insulationBattWidth = insulationBattWidth
    }

    public static let gips = Sheet(name: "Gipsplate 12,5 mm", thickness: 12.5)
    public static let osb = Sheet(name: "OSB 12 mm", thickness: 12)
    public static let windBoard = Sheet(name: "Vindsperre GU 9 mm", thickness: 9, width: 1200, length: 2700, screwsPerSquareMetre: 12)

    public static let interior = WallConstruction(id: "innervegg-98", name: "Innervegg 48×98 c/c 600, gips begge sider",
                                                  leftCladding: [gips], rightCladding: [gips], insulation: "Mineralull 100 mm")
    public static let wetRoom = WallConstruction(id: "vatrom-98", name: "Våtromsvegg 48×98 c/c 400, gips + våtromsplate",
                                                 spacing: 400, leftCladding: [gips], rightCladding: [gips], insulation: "Mineralull 100 mm")
    public static let exterior = WallConstruction(id: "yttervegg-198", name: "Yttervegg 48×198 c/c 600, gips inne, GU ute",
                                                  studDepth: 198, leftCladding: [gips], rightCladding: [windBoard], insulation: "Mineralull 200 mm")

    public static let catalog: [WallConstruction] = [interior, wetRoom, exterior]

    public static func named(_ id: String?) -> WallConstruction? { catalog.first { $0.id == id } }

    /// Default construction for a wall without an explicit choice.
    public static func `default`(for spec: WallSpec) -> WallConstruction { spec.isExterior ? exterior : interior }
}

/// Framing and cladding quantities for stud walls.
public enum WallQuantities {
    public static func bill(for spec: WallSpec, name: String, construction: WallConstruction? = nil) -> BillOfMaterials {
        let c = construction ?? WallConstruction.named(spec.construction) ?? WallConstruction.default(for: spec)
        var bom = BillOfMaterials()
        let studSize = "\(Int(c.studWidth))×\(Int(c.studDepth))"
        let lumber = "Konstruksjonsvirke C24 \(studSize)"
        let plateThickness = c.studWidth
        let studLength = spec.height - 2 * plateThickness
        var studCount = 0
        var grossArea = 0.0, openingArea = 0.0

        for i in 0..<spec.segmentCount {
            let len = spec.segmentLength(i)
            let openings = spec.openings.filter { $0.segment == i }
            let segName = spec.segmentCount > 1 ? "\(name) seg \(i + 1)" : name
            // Plates.
            let doorWidths = openings.filter { $0.sill <= Tolerance.length }.reduce(0.0) { $0 + $1.width }
            bom.parts.append(Part(name: "Toppsvill", material: lumber, thickness: c.studWidth, width: c.studDepth, length: len, quantity: 1, source: segName))
            bom.parts.append(Part(name: "Bunnsvill", material: lumber, thickness: c.studWidth, width: c.studDepth, length: max(0, len - doorWidths), quantity: 1,
                                  notes: doorWidths > 0 ? "kappes ved dør" : "", source: segName))
            // Regular studs at c/c spacing plus one at the far end.
            let regular = Int(((len - c.studWidth) / c.spacing).rounded(.down)) + 2
            studCount += regular
            bom.parts.append(Part(name: "Stender", material: lumber, thickness: c.studWidth, width: c.studDepth, length: studLength, quantity: regular, source: segName))
            // Openings: two extra studs, a header (losholt) and cripples.
            for o in openings {
                let top = o.sill + o.height
                bom.parts.append(Part(name: "Stender ved \(o.kind.title.lowercased())", material: lumber, thickness: c.studWidth, width: c.studDepth, length: studLength, quantity: 2, source: segName))
                bom.parts.append(Part(name: "Losholt over \(o.kind.title.lowercased())", material: lumber, thickness: c.studWidth, width: c.studDepth, length: o.width + 2 * c.studWidth, quantity: 1, source: segName))
                let above = spec.height - plateThickness - top - c.studWidth
                if above > 50 {
                    let n = max(1, Int((o.width / c.spacing).rounded(.up)))
                    bom.parts.append(Part(name: "Kubbing over \(o.kind.title.lowercased())", material: lumber, thickness: c.studWidth, width: c.studDepth, length: above, quantity: n, source: segName))
                }
                if o.sill > 50 {
                    bom.parts.append(Part(name: "Losholt under vindu", material: lumber, thickness: c.studWidth, width: c.studDepth, length: o.width + 2 * c.studWidth, quantity: 1, source: segName))
                    let n = max(1, Int((o.width / c.spacing).rounded(.up)))
                    bom.parts.append(Part(name: "Kubbing under vindu", material: lumber, thickness: c.studWidth, width: c.studDepth, length: max(0, o.sill - plateThickness - c.studWidth), quantity: n, source: segName))
                }
                openingArea += o.width * o.height
            }
            grossArea += len * spec.height
            // Cladding: vertical sheets, whole columns × rows.
            for (sideName, sheets) in [("venstre side", c.leftCladding), ("høyre side", c.rightCladding)] {
                for sheet in sheets {
                    let columns = Int((len / sheet.width).rounded(.up))
                    let rows = Int((spec.height / sheet.length).rounded(.up))
                    bom.parts.append(Part(name: "\(sheet.name) \(sideName)", material: sheet.name, thickness: sheet.thickness, width: sheet.width, length: sheet.length,
                                          quantity: columns * rows, isSheet: true, isStockSheet: true, notes: "\(columns) × \(rows) plater, kappes ved åpninger", source: segName))
                    bom.items.append(Item(name: "Skruer til \(sheet.name.lowercased())", unit: "stk",
                                          quantity: (len * spec.height / 1_000_000 * sheet.screwsPerSquareMetre).rounded(.up), source: segName))
                }
            }
        }
        let netArea = max(0, grossArea - openingArea) / 1_000_000
        if let ins = c.insulation {
            let battArea = c.insulationBattWidth * 1200 / 1_000_000
            bom.items.append(Item(name: "\(ins) (\(Int(c.insulationBattWidth)) mm bredde)", unit: "stk", quantity: (netArea / battArea * 1.05).rounded(.up),
                                  notes: String(format: "%.1f m² netto veggflate", netArea), source: name))
        }
        bom.items.append(Item(name: "Spiker/skruer stenderverk", unit: "stk", quantity: Double(studCount * 8 + spec.openings.count * 24), source: name))
        return bom
    }
}
