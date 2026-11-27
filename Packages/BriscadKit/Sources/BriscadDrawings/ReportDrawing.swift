import BriscadCore
import BriscadGeometry
import Foundation

/// Text-oriented report pages (compliance, cut lists) built from the same primitives
/// as the plans, so they share the PDF exporter.
public enum ReportDrawing {
    public struct Row: Sendable { public var cells: [String]; public var emphasis: Bool; public init(_ cells: [String], emphasis: Bool = false) { self.cells = cells; self.emphasis = emphasis } }
    public struct Table: Sendable {
        public var title: String
        public var columns: [String]
        public var widths: [Double]      // paper mm
        public var rows: [Row]
        public init(title: String, columns: [String], widths: [Double], rows: [Row]) {
            self.title = title; self.columns = columns; self.widths = widths; self.rows = rows
        }
    }

    public struct Options: Sendable {
        public var projectName = "Briscad"
        public var subtitle = ""
        public var pageWidth = DrawingPage.a4Landscape.width
        public var pageHeight = DrawingPage.a4Landscape.height
        public var margin = 12.0
        public var date = Date()
        public init() {}
    }

    /// Lays tables out over as many pages as needed.
    public static func pages(title: String, intro: [String], tables: [Table], options o: Options = Options()) -> [DrawingPage] {
        var pages: [DrawingPage] = []
        var items: [DrawingItem] = []
        let top = o.pageHeight - o.margin
        var y = top
        let lineH = 4.2
        func newPage() {
            pages.append(DrawingPage(width: o.pageWidth, height: o.pageHeight, title: title, items: items))
            items = []
            y = top
        }
        func ensure(_ h: Double) { if y - h < o.margin + 8 { finishPage(); } }
        func finishPage() {
            let f = DateFormatter(); f.dateFormat = "dd.MM.yyyy"
            items.append(.line(Vec2(o.margin, o.margin + 5), Vec2(o.pageWidth - o.margin, o.margin + 5), width: 0.2, dashed: false))
            items.append(.text("\(o.projectName) · \(title) · \(f.string(from: o.date)) · side \(pages.count + 1)", at: Vec2(o.margin, o.margin + 1.5), size: 2.2, angle: 0, align: .left))
            items.append(.text("Briscad – utkast, kontroller mot gjeldende regelverk og leverandørdata", at: Vec2(o.pageWidth - o.margin, o.margin + 1.5), size: 2.0, angle: 0, align: .right))
            newPage()
        }
        items.append(.text(title, at: Vec2(o.margin, y - 5), size: 6, angle: 0, align: .left))
        y -= 8
        if !o.subtitle.isEmpty { items.append(.text(o.subtitle, at: Vec2(o.margin, y - 3), size: 3.2, angle: 0, align: .left)); y -= 6 }
        for line in intro {
            ensure(lineH)
            items.append(.text(line, at: Vec2(o.margin, y - 3), size: 2.8, angle: 0, align: .left))
            y -= lineH
        }
        y -= 2
        for table in tables {
            ensure(lineH * 3)
            items.append(.text(table.title, at: Vec2(o.margin, y - 3.5), size: 3.6, angle: 0, align: .left))
            y -= 6
            func header() {
                var x = o.margin
                for (i, c) in table.columns.enumerated() {
                    items.append(.text(c, at: Vec2(x + 1, y - 3), size: 2.5, angle: 0, align: .left))
                    x += table.widths[min(i, table.widths.count - 1)]
                }
                items.append(.line(Vec2(o.margin, y - 4.2), Vec2(min(o.pageWidth - o.margin, o.margin + table.widths.reduce(0, +)), y - 4.2), width: 0.3, dashed: false))
                y -= lineH + 0.5
            }
            header()
            for row in table.rows {
                if y - lineH < o.margin + 8 { finishPage(); header() }
                var x = o.margin
                for (i, c) in row.cells.enumerated() {
                    let w = table.widths[min(i, table.widths.count - 1)]
                    let text = truncate(c, maxChars: Int(w / 1.45))
                    items.append(.text(text, at: Vec2(x + 1, y - 3), size: row.emphasis ? 2.6 : 2.4, angle: 0, align: .left))
                    x += w
                }
                items.append(.line(Vec2(o.margin, y - 4.1), Vec2(min(o.pageWidth - o.margin, o.margin + table.widths.reduce(0, +)), y - 4.1), width: 0.1, dashed: false))
                y -= lineH
            }
            y -= 4
        }
        finishPage()
        return pages
    }

    public static func truncate(_ s: String, maxChars: Int) -> String {
        guard maxChars > 3, s.count > maxChars else { return s }
        return String(s.prefix(maxChars - 1)) + "…"
    }
}
