import BriscadCore
import BriscadGeometry
import Foundation

/// Frame, title block, scale bar and north arrow shared by every drawing page.
public enum SheetDecor {
    public static let titleBlockHeight = 30.0

    /// Page frame and a title block along the bottom.
    public static func frame(_ items: inout [DrawingItem], width pw: Double, height ph: Double, margin m: Double,
                             project: String, title: String, scaleText: String, date: Date, sheetNumber: String? = nil) {
        items.append(.polyline([Vec2(m, m), Vec2(pw - m, m), Vec2(pw - m, ph - m), Vec2(m, ph - m)], width: 0.5, closed: true))
        items.append(.line(Vec2(m, m + titleBlockHeight), Vec2(pw - m, m + titleBlockHeight), width: 0.5, dashed: false))
        let f = DateFormatter(); f.dateFormat = "dd.MM.yyyy"
        items.append(.text(project, at: Vec2(m + 5, m + 20), size: 5, angle: 0, align: .left))
        items.append(.text(title, at: Vec2(m + 5, m + 11), size: 4, angle: 0, align: .left))
        items.append(.text("\(scaleText)  ·  \(f.string(from: date))", at: Vec2(m + 5, m + 4), size: 2.8, angle: 0, align: .left))
        if let sheetNumber {
            items.append(.line(Vec2(pw - m - 40, m), Vec2(pw - m - 40, m + titleBlockHeight), width: 0.35, dashed: false))
            items.append(.text("Tegning", at: Vec2(pw - m - 37, m + 22), size: 2.2, angle: 0, align: .left))
            items.append(.text(sheetNumber, at: Vec2(pw - m - 20, m + 9), size: 7, angle: 0, align: .center))
            items.append(.text("Briscad – utkast", at: Vec2(pw - m - 45, m + 4), size: 2.5, angle: 0, align: .right))
        } else {
            items.append(.text("Briscad – utkast", at: Vec2(pw - m - 5, m + 4), size: 2.5, angle: 0, align: .right))
        }
    }

    /// Alternating black/white scale bar starting at `origin` (paper mm), in whole metres.
    public static func scaleBar(_ items: inout [DrawingItem], at origin: Vec2, scale: Double) {
        // Pick a total length of about 50 paper mm, rounded to 1/2/5 metres.
        let target = 50 * scale / 1000
        let total = [0.5, 1, 2, 5, 10, 20, 50].first { $0 >= target / 1.5 } ?? 50
        let segments = total <= 1 ? 5 : (total <= 2 ? 4 : 5)
        let seg = total * 1000 / Double(segments) / scale
        for i in 0..<segments {
            let x = origin.x + Double(i) * seg
            let rect = Polygon2(outer: [Vec2(x, origin.y), Vec2(x + seg, origin.y), Vec2(x + seg, origin.y + 2), Vec2(x, origin.y + 2)])
            items.append(.polygon(rect, fill: i % 2 == 0 ? 0 : 1, stroke: 0.2))
        }
        items.append(.text("0", at: Vec2(origin.x, origin.y + 3), size: 2, angle: 0, align: .center))
        items.append(.text(String(format: total < 1 ? "%.1f m" : "%.0f m", total), at: Vec2(origin.x + Double(segments) * seg, origin.y + 3), size: 2, angle: 0, align: .center))
    }

    /// North arrow: `angle` is the direction of north on the page (radians, 0 = up).
    public static func northArrow(_ items: inout [DrawingItem], at c: Vec2, angle: Double = 0, size: Double = 8) {
        items.append(.arc(center: c, radius: size, start: 0, end: 2 * .pi, width: 0.25))
        func rot(_ v: Vec2) -> Vec2 { Vec2(v.x * cos(angle) - v.y * sin(angle), v.x * sin(angle) + v.y * cos(angle)) }
        let tip = c + rot(Vec2(0, size)), l = c + rot(Vec2(-size * 0.4, -size * 0.6)), r = c + rot(Vec2(size * 0.4, -size * 0.6))
        items.append(.polygon(Polygon2(outer: [tip, c, l]), fill: 0, stroke: 0.25))
        items.append(.polygon(Polygon2(outer: [tip, r, c]), fill: 1, stroke: 0.25))
        items.append(.text("N", at: c + rot(Vec2(0, size + 3)), size: 3, angle: 0, align: .center))
    }
}
