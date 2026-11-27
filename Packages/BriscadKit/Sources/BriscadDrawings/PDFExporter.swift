import BriscadCore
import BriscadGeometry
import CoreGraphics
import CoreText
import Foundation

/// Writes drawing pages to a vector PDF with Core Graphics (1 paper mm = 72/25.4 pt).
public enum PDFExporter {
    static let pt = 72.0 / 25.4

    public static func write(_ pages: [DrawingPage], to url: URL) throws {
        guard let first = pages.first else { throw CocoaError(.fileWriteUnknown) }
        var box = CGRect(x: 0, y: 0, width: first.width * pt, height: first.height * pt)
        guard let ctx = CGContext(url as CFURL, mediaBox: &box, nil) else { throw CocoaError(.fileWriteUnknown) }
        for page in pages {
            var pageBox = CGRect(x: 0, y: 0, width: page.width * pt, height: page.height * pt)
            ctx.beginPDFPage([kCGPDFContextMediaBox as String: NSData(bytes: &pageBox, length: MemoryLayout<CGRect>.size)] as CFDictionary)
            draw(page, in: ctx)
            ctx.endPDFPage()
        }
        ctx.closePDF()
    }

    public static func draw(_ page: DrawingPage, in ctx: CGContext) {
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        func pt2(_ p: Vec2) -> CGPoint { CGPoint(x: p.x * pt, y: p.y * pt) }
        for item in page.items {
            switch item {
            case .line(let a, let b, let width, let dashed):
                ctx.setStrokeColor(gray: 0, alpha: 1)
                ctx.setLineWidth(width * pt)
                ctx.setLineDash(phase: 0, lengths: dashed ? [3 * pt, 1.5 * pt] : [])
                ctx.move(to: pt2(a)); ctx.addLine(to: pt2(b)); ctx.strokePath()
            case .polyline(let pts, let width, let closed, let dashed):
                guard let f = pts.first else { continue }
                ctx.setStrokeColor(gray: 0, alpha: 1)
                ctx.setLineWidth(width * pt)
                ctx.setLineDash(phase: 0, lengths: dashed ? [3 * pt, 1.5 * pt] : [])
                ctx.move(to: pt2(f))
                for p in pts.dropFirst() { ctx.addLine(to: pt2(p)) }
                if closed { ctx.closePath() }
                ctx.strokePath()
            case .polygon(let poly, let fill, let stroke):
                ctx.setLineDash(phase: 0, lengths: [])
                let path = CGMutablePath()
                for ring in [poly.outer] + poly.holes where ring.count >= 3 {
                    path.move(to: pt2(ring[0]))
                    for p in ring.dropFirst() { path.addLine(to: pt2(p)) }
                    path.closeSubpath()
                }
                ctx.addPath(path)
                ctx.setFillColor(gray: fill, alpha: 1)
                ctx.fillPath(using: .evenOdd)
                if stroke > 0 {
                    ctx.addPath(path)
                    ctx.setStrokeColor(gray: 0, alpha: 1)
                    ctx.setLineWidth(stroke * pt)
                    ctx.strokePath()
                }
            case .arc(let c, let r, let start, let end, let width):
                ctx.setStrokeColor(gray: 0, alpha: 1)
                ctx.setLineWidth(width * pt)
                ctx.setLineDash(phase: 0, lengths: [])
                var e = end
                while e < start { e += 2 * .pi }
                let clockwise = (e - start) > .pi
                ctx.addArc(center: pt2(c), radius: r * pt, startAngle: start, endAngle: end, clockwise: clockwise)
                ctx.strokePath()
            case .text(let s, let at, let size, let angle, let align):
                let font = CTFontCreateWithName("Helvetica" as CFString, size * pt, nil)
                let attr = [kCTFontAttributeName: font, kCTForegroundColorAttributeName: CGColor(gray: 0, alpha: 1)] as CFDictionary
                let line = CTLineCreateWithAttributedString(CFAttributedStringCreate(nil, s as CFString, attr))
                let w = CTLineGetTypographicBounds(line, nil, nil, nil)
                ctx.saveGState()
                ctx.translateBy(x: at.x * pt, y: at.y * pt)
                ctx.rotate(by: angle)
                let dx: Double = align == .left ? 0 : (align == .center ? -w / 2 : -w)
                ctx.textPosition = CGPoint(x: dx, y: -size * pt * 0.35)
                CTLineDraw(line, ctx)
                ctx.restoreGState()
            }
        }
    }
}
