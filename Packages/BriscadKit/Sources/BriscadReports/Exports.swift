import BriscadCore
import BriscadDrawings
import BriscadGeometry
import BriscadIO
import BriscadModel
import BriscadParametric
import BriscadQuantities
import Foundation

extension Reports {
    /// Cut list, items, cost estimate and room schedule as an XLSX workbook.
    public static func quantitiesWorkbook(model: Model) -> [XLSXWriter.Sheet] {
        let bill = ModelQuantities.bill(for: model)
        typealias C = XLSXWriter.Cell
        var parts: [[C]] = [[.text("Kilde"), .text("Del"), .text("Materiale"), .text("Tykkelse (mm)"), .text("Bredde (mm)"), .text("Lengde (mm)"), .text("Antall"), .text("Merknad")]]
        for p in bill.mergedParts {
            parts.append([.text(p.source), .text(p.name), .text(p.material), .number(p.thickness), .number(p.width), .number(p.length.rounded()), .number(Double(p.quantity)), .text(p.notes)])
        }
        var items: [[C]] = [[.text("Kilde"), .text("Vare"), .text("Antall"), .text("Enhet"), .text("Merknad")]]
        for i in bill.mergedItems { items.append([.text(i.source), .text(i.name), .number(i.quantity), .text(i.unit), .text(i.notes)]) }
        let cost = CostEstimate.estimate(bill, prices: model.settings.prices)
        var costRows: [[C]] = [[.text("Beskrivelse"), .text("Kilde"), .text("Mengde"), .text("Enhet"), .text("Enhetspris (kr)"), .text("Sum (kr)")]]
        for l in cost.lines {
            costRows.append([.text(l.description), .text(l.source), .number((l.quantity * 100).rounded() / 100), .text(l.unit),
                             l.unitPrice.map { .number($0) } ?? .text("–"), .number(l.total.rounded())])
        }
        costRows.append([.text("Sum materialer (veiledende)"), .text(""), .text(""), .text(""), .text(""), .number(cost.total.rounded())])
        var rooms: [[C]] = [[.text("Etasje"), .text("Rom"), .text("Bruk"), .text("Netto areal (m²)"), .text("Omkrets (m)")]]
        for level in model.settings.sortedLevels {
            for r in model.detectRooms() where abs(r.z - level.elevation) <= 50 {
                let a = model.settings.annotation(for: r.polygon, z: r.z)
                rooms.append([.text(level.name), .text(a?.name ?? "Rom \(r.id + 1)"), .text(a?.usage.title ?? "–"),
                              .number((r.areaSquareMetres * 100).rounded() / 100), .number((r.perimeter / 10).rounded() / 100)])
            }
        }
        return [
            XLSXWriter.Sheet(name: "Kappliste", rows: parts, widths: [24, 24, 32, 12, 12, 12, 8, 30]),
            XLSXWriter.Sheet(name: "Varer", rows: items, widths: [24, 40, 10, 8, 30]),
            XLSXWriter.Sheet(name: "Kostnadsoverslag", rows: costRows, widths: [50, 24, 10, 8, 14, 12]),
            XLSXWriter.Sheet(name: "Romliste", rows: rooms, widths: [16, 24, 18, 16, 12]),
        ]
    }

    /// Cost estimate as a PDF table.
    public static func costPages(model: Model, projectName: String) -> [DrawingPage] {
        let cost = CostEstimate.estimate(model)
        var o = ReportDrawing.Options()
        o.projectName = projectName
        let rows = cost.lines.filter { $0.unitPrice != nil }.map {
            ReportDrawing.Row([ReportDrawing.truncate($0.description, maxChars: 60), $0.source, String(format: "%.2f %@", $0.quantity, $0.unit),
                               String(format: "%.0f", $0.unitPrice ?? 0), String(format: "%.0f", $0.total)])
        }
        let intro = [String(format: "Veiledende materialkostnad: %.0f kr inkl. mva.", cost.total),
                     "\(cost.unpriced) linjer uten pris i prislisten er ikke tatt med. Prisene er eksempler og må erstattes med leverandørens."]
        return ReportDrawing.pages(title: "Kostnadsoverslag", intro: intro, tables: [
            ReportDrawing.Table(title: "Materialer med pris", columns: ["Beskrivelse", "Kilde", "Mengde", "Pris", "Sum"], widths: [110, 60, 35, 30, 38], rows: rows),
        ], options: o)
    }

    /// Printable part labels: A4 portrait sheets of 3 × 8 stickers (70 × 37 mm), one per piece.
    public static func labelPages(model: Model, projectName: String) -> [DrawingPage] {
        let parts = ModelQuantities.bill(for: model).mergedParts
        var labels: [(String, String, String, String)] = []
        var n = 0
        for p in parts {
            for k in 0..<p.quantity {
                n += 1
                labels.append(("\(n)  \(p.name)" + (p.quantity > 1 ? " (\(k + 1)/\(p.quantity))" : ""), p.dimensionString + " mm", p.material, p.source + (p.notes.isEmpty ? "" : " · " + p.notes)))
            }
        }
        var pages: [DrawingPage] = []
        let cols = 3, rows = 8, w = 70.0, h = 37.0, top = 297.0 - 0.5
        for start in stride(from: 0, to: labels.count, by: cols * rows) {
            var items: [DrawingItem] = []
            for (i, l) in labels[start..<min(labels.count, start + cols * rows)].enumerated() {
                let x = Double(i % cols) * w, y = top - Double(i / cols + 1) * h
                items.append(.polyline([Vec2(x + 1, y + 1), Vec2(x + w - 1, y + 1), Vec2(x + w - 1, y + h - 1), Vec2(x + 1, y + h - 1)], width: 0.1, closed: true, dashed: true))
                items.append(.text(ReportDrawing.truncate(l.0, maxChars: 34), at: Vec2(x + 4, y + h - 9), size: 3.4, angle: 0, align: .left))
                items.append(.text(l.1, at: Vec2(x + 4, y + h - 17), size: 4.2, angle: 0, align: .left))
                items.append(.text(ReportDrawing.truncate(l.2, maxChars: 40), at: Vec2(x + 4, y + h - 24), size: 2.6, angle: 0, align: .left))
                items.append(.text(ReportDrawing.truncate(l.3, maxChars: 44), at: Vec2(x + 4, y + h - 30), size: 2.2, angle: 0, align: .left))
                items.append(.text(projectName, at: Vec2(x + w - 4, y + 4), size: 1.8, angle: 0, align: .right))
            }
            pages.append(DrawingPage(width: 210, height: 297, title: "Etiketter", items: items))
        }
        return pages
    }
}
