import BriscadCore
import BriscadDrawings
import BriscadGeometry
import BriscadModel
import BriscadParametric
import BriscadQuantities
import BriscadRules
import Foundation

/// PDF reports assembled from rules and quantities.
public enum Reports {
    @MainActor
    public static func compliancePages(model: Model, projectName: String) -> [DrawingPage] {
        let (rooms, results) = FactsBuilder.evaluate(model)
        var o = ReportDrawing.Options()
        o.projectName = projectName
        o.subtitle = "Regelsett: \((try? RuleSet.bundled(model.settings.compliance.ruleSet))?.name ?? "TEK17") · tilgjengelig boenhet: \(model.settings.compliance.tilgjengeligBoenhet ? "ja" : "nei")"
        let fails = results.filter { $0.status == .fail }
        let infos = results.filter { $0.status == .info }
        let passes = results.filter { $0.status == .pass }
        var intro = ["\(fails.count) avvik, \(passes.count) oppfylte kontroller, \(infos.count) opplysninger.",
                     "Tallene i regelsettet er merket som uverifiserte og må kontrolleres mot gjeldende TEK17 og veiledning fra DiBK."]
        var roomRows: [ReportDrawing.Row] = []
        for level in model.settings.sortedLevels {
            let mine = rooms.filter { abs($0.z - level.elevation) <= 50 }
            guard !mine.isEmpty else { continue }
            let bra = model.grossInternalArea(level: level) / 1_000_000
            roomRows.append(ReportDrawing.Row([level.name, "", "", String(format: "BRA %.1f m²", bra)], emphasis: true))
            for r in mine {
                let a = model.settings.annotation(for: r.polygon, z: r.z)
                let subject = results.first { $0.subjectID == "room-\(r.id)" }
                let height = subject.flatMap { s in results.first { $0.subjectID == s.subjectID } }.map { _ in "" } ?? ""
                _ = height
                roomRows.append(ReportDrawing.Row(["  " + (a?.name ?? "Rom \(r.id + 1)"), a?.usage.title ?? "–", String(format: "%.2f m²", r.areaSquareMetres),
                                                   results.filter { $0.subjectID == "room-\(r.id)" && $0.status == .fail }.isEmpty ? "ok" : "\(results.filter { $0.subjectID == "room-\(r.id)" && $0.status == .fail }.count) avvik"]))
            }
        }
        intro.append("Netto gulvareal totalt: " + String(format: "%.1f m²", rooms.reduce(0) { $0 + $1.areaSquareMetres }))
        let rowsFor: ([RuleResult]) -> [ReportDrawing.Row] = { list in
            list.map { ReportDrawing.Row([$0.rule.source, $0.rule.title, $0.subjectName, $0.status == .pass ? "Oppfylt" : $0.message]) }
        }
        let widths = [34.0, 58, 40, 141]
        let tables = [
            ReportDrawing.Table(title: "Rom og arealer", columns: ["Rom", "Bruk", "Netto areal", "Status"], widths: [70, 50, 40, 60], rows: roomRows),
            ReportDrawing.Table(title: "Avvik (\(fails.count))", columns: ["Kilde", "Krav", "Gjelder", "Melding"], widths: widths, rows: rowsFor(fails)),
            ReportDrawing.Table(title: "Opplysninger (\(infos.count))", columns: ["Kilde", "Krav", "Gjelder", "Melding"], widths: widths, rows: rowsFor(infos)),
            ReportDrawing.Table(title: "Oppfylt (\(passes.count))", columns: ["Kilde", "Krav", "Gjelder", "Status"], widths: widths, rows: rowsFor(passes)),
        ]
        return ReportDrawing.pages(title: "Kontroll mot TEK17", intro: intro, tables: tables, options: o)
    }

    public static func cutListPages(model: Model, projectName: String) -> [DrawingPage] {
        let summary = ModelQuantities.summary(for: model)
        var o = ReportDrawing.Options()
        o.projectName = projectName
        let parts = summary.bill.mergedParts
        let items = summary.bill.mergedItems
        var tables: [ReportDrawing.Table] = []
        // Nesting summary.
        var nestRows: [ReportDrawing.Row] = []
        for r in summary.linear {
            nestRows.append(ReportDrawing.Row([r.material, "\(r.stocks.count) lengder", String(format: "%.1f m", r.totalLength / 1000), String(format: "%.0f %% utnyttelse", r.utilisation * 100)]))
        }
        for r in summary.sheets {
            nestRows.append(ReportDrawing.Row([r.material, "\(r.sheets.count) plater", r.sheets.first.map { "\(Int($0.width)) × \(Int($0.height))" } ?? "", String(format: "%.0f %% utnyttelse", r.utilisation * 100)]))
        }
        tables.append(ReportDrawing.Table(title: "Innkjøp (kapp fra standardlengder og plater)", columns: ["Materiale", "Antall", "Mengde", "Utnyttelse"], widths: [100, 40, 50, 60], rows: nestRows))
        // Door and window schedule.
        var openingRows: [ReportDrawing.Row] = []
        for level in model.settings.sortedLevels {
            for e in model.allEntities {
                guard let wall = e.content.wall else { continue }
                let t = model.worldTransform(of: e.id)
                guard abs(t.apply(toPoint: Vec3(0, 0, wall.baseZ)).z - level.elevation) <= 50 else { continue }
                for (i, o) in wall.openings.enumerated() {
                    openingRows.append(ReportDrawing.Row([
                        level.name, "\(e.name) / \(i + 1)", o.kind.title,
                        "\(Int(o.width.rounded())) × \(Int(o.height.rounded()))",
                        o.kind == .door ? "" : "\(Int(o.sill.rounded()))",
                        o.shape == .rectangle ? "" : o.shape.title,
                        o.kind == .door ? "hengsel \(o.hinge.title.lowercased())" : String(format: "%.2f m² glass", o.glassArea / 1_000_000),
                    ]))
                }
            }
        }
        if !openingRows.isEmpty {
            tables.append(ReportDrawing.Table(title: "Dør- og vindusliste (hull i vegg, mm)", columns: ["Etasje", "Vegg / nr", "Type", "B × H", "Brystning", "Form", "Merknad"],
                                              widths: [32, 60, 24, 32, 24, 30, 70], rows: openingRows))
        }
        // Parts per source.
        let sources = Array(Set(parts.map(\.source) + items.map(\.source))).sorted()
        for source in sources {
            var rows = parts.filter { $0.source == source }.map {
                ReportDrawing.Row([$0.name, $0.material, $0.dimensionString, "\($0.quantity)", $0.notes])
            }
            rows += items.filter { $0.source == source }.map {
                ReportDrawing.Row([$0.name, "", "", String(format: $0.quantity == $0.quantity.rounded() ? "%.0f %@" : "%.1f %@", $0.quantity, $0.unit), $0.notes])
            }
            tables.append(ReportDrawing.Table(title: source, columns: ["Del", "Materiale", "T × B × L (mm)", "Antall", "Merknad"], widths: [60, 70, 48, 22, 73], rows: rows))
        }
        var pages = ReportDrawing.pages(title: "Kappliste og mengder", intro: ["\(parts.reduce(0) { $0 + $1.quantity }) deler i \(parts.count) linjer, \(items.count) varelinjer."], tables: tables, options: o)
        // Nesting diagrams: one page per material, sheets drawn to scale.
        for r in summary.sheets where r.sheets.contains(where: { $0.placements.count > 1 }) {
            pages.append(nestingPage(r, options: o))
        }
        for r in summary.linear where !r.stocks.isEmpty {
            pages.append(linearPage(r, options: o))
        }
        return pages
    }

    static func nestingPage(_ r: SheetNesting.Result, options o: ReportDrawing.Options) -> DrawingPage {
        var items: [DrawingItem] = []
        items.append(.text("Platekapp: \(r.material)", at: Vec2(o.margin, o.pageHeight - o.margin - 5), size: 5, angle: 0, align: .left))
        items.append(.text("\(r.sheets.count) plater, \(String(format: "%.0f %%", r.utilisation * 100)) utnyttelse", at: Vec2(o.margin, o.pageHeight - o.margin - 11), size: 3, angle: 0, align: .left))
        guard let first = r.sheets.first else { return DrawingPage(width: o.pageWidth, height: o.pageHeight, title: "Platekapp", items: items) }
        let availW = o.pageWidth - 2 * o.margin, availH = o.pageHeight - 2 * o.margin - 20
        let perRow = max(1, Int(availW / 45))
        let cellW = availW / Double(perRow)
        let scale = min((cellW - 6) / first.width, (availH / Double((r.sheets.count + perRow - 1) / perRow) - 10) / first.height, 0.06)
        for (i, sheet) in r.sheets.enumerated() {
            let col = i % perRow, row = i / perRow
            let ox = o.margin + Double(col) * cellW
            let oy = o.pageHeight - o.margin - 20 - Double(row + 1) * (sheet.height * scale + 10)
            items.append(.polyline([Vec2(ox, oy), Vec2(ox + sheet.width * scale, oy), Vec2(ox + sheet.width * scale, oy + sheet.height * scale), Vec2(ox, oy + sheet.height * scale)], width: 0.3, closed: true))
            for p in sheet.placements {
                let x = ox + p.x * scale, y = oy + p.y * scale
                items.append(.polyline([Vec2(x, y), Vec2(x + p.width * scale, y), Vec2(x + p.width * scale, y + p.height * scale), Vec2(x, y + p.height * scale)], width: 0.15, closed: true))
                if p.width * scale > 8 && p.height * scale > 5 {
                    items.append(.text(p.partName, at: Vec2(x + p.width * scale / 2, y + p.height * scale / 2 + 0.8), size: 1.6, angle: 0, align: .center))
                    items.append(.text("\(Int(p.width))×\(Int(p.height))", at: Vec2(x + p.width * scale / 2, y + p.height * scale / 2 - 1.4), size: 1.4, angle: 0, align: .center))
                }
            }
            items.append(.text("Plate \(i + 1): \(String(format: "%.0f %%", sheet.utilisation * 100))", at: Vec2(ox, oy - 3), size: 2, angle: 0, align: .left))
        }
        return DrawingPage(width: o.pageWidth, height: o.pageHeight, title: "Platekapp \(r.material)", items: items)
    }

    static func linearPage(_ r: LinearNesting.Result, options o: ReportDrawing.Options) -> DrawingPage {
        var items: [DrawingItem] = []
        items.append(.text("Kapp: \(r.material)", at: Vec2(o.margin, o.pageHeight - o.margin - 5), size: 5, angle: 0, align: .left))
        items.append(.text("\(r.stocks.count) lengder, \(String(format: "%.1f m", r.totalLength / 1000)), \(String(format: "%.0f %%", r.utilisation * 100)) utnyttelse", at: Vec2(o.margin, o.pageHeight - o.margin - 11), size: 3, angle: 0, align: .left))
        let scale = (o.pageWidth - 2 * o.margin - 30) / 6000
        var y = o.pageHeight - o.margin - 20
        for (i, stock) in r.stocks.prefix(40).enumerated() {
            if y < o.margin + 8 { break }
            items.append(.text("\(i + 1)", at: Vec2(o.margin, y - 2), size: 2, angle: 0, align: .left))
            let x0 = o.margin + 8
            items.append(.polyline([Vec2(x0, y - 3.5), Vec2(x0 + stock.length * scale, y - 3.5), Vec2(x0 + stock.length * scale, y), Vec2(x0, y)], width: 0.3, closed: true))
            var x = x0
            for cut in stock.cuts {
                items.append(.line(Vec2(x + cut.length * scale, y - 3.5), Vec2(x + cut.length * scale, y), width: 0.2, dashed: false))
                if cut.length * scale > 10 { items.append(.text("\(cut.partName) \(Int(cut.length))", at: Vec2(x + cut.length * scale / 2, y - 2.6), size: 1.5, angle: 0, align: .center)) }
                x += (cut.length + 3) * scale
            }
            items.append(.text("\(Int(stock.length)) mm, rest \(Int(stock.waste))", at: Vec2(x0 + stock.length * scale + 2, y - 2.6), size: 1.8, angle: 0, align: .left))
            y -= 5.5
        }
        if r.stocks.count > 40 { items.append(.text("… og \(r.stocks.count - 40) lengder til", at: Vec2(o.margin, y - 2), size: 2, angle: 0, align: .left)) }
        return DrawingPage(width: o.pageWidth, height: o.pageHeight, title: "Kapp \(r.material)", items: items)
    }
}
