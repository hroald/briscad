import BriscadCore
import BriscadGeometry
import Foundation

/// One-dimensional cutting stock: linear parts cut from standard lengths.
public enum LinearNesting {
    public struct Cut: Sendable, Equatable { public var partName: String; public var length: Double }
    public struct Stock: Sendable, Equatable {
        public var length: Double
        public var cuts: [Cut]
        public var kerf: Double
        public var used: Double { cuts.reduce(0) { $0 + $1.length } + Double(max(0, cuts.count - 1)) * kerf }
        public var waste: Double { length - used }
    }
    public struct Result: Sendable, Equatable {
        public var material: String
        public var stocks: [Stock]
        public var totalLength: Double { stocks.reduce(0) { $0 + $1.length } }
        public var totalWaste: Double { stocks.reduce(0) { $0 + $1.waste } }
        public var utilisation: Double { totalLength > 0 ? 1 - totalWaste / totalLength : 0 }
    }

    public static let standardLengths: [Double] = [2400, 3000, 3600, 4200, 4800, 5400, 6000]

    /// First-fit decreasing with a kerf; a new bar gets the smallest standard length
    /// that fits the part (long parts first means few short bars).
    public static func nest(_ parts: [Part], material: String, stockLengths: [Double] = standardLengths, kerf: Double = 3) -> Result {
        var pieces: [Cut] = []
        for p in parts where p.material == material && !p.isSheet {
            for _ in 0..<p.quantity { pieces.append(Cut(partName: p.name, length: p.length)) }
        }
        pieces.sort { $0.length > $1.length }
        var stocks: [Stock] = []
        let sorted = stockLengths.sorted()
        for piece in pieces {
            let need = piece.length
            if let i = stocks.indices.first(where: { stocks[$0].waste - kerf >= need }) {
                stocks[i].cuts.append(piece)
            } else {
                let length = sorted.first { $0 >= need } ?? (sorted.last ?? need)
                stocks.append(Stock(length: max(length, need), cuts: [piece], kerf: kerf))
            }
        }
        return Result(material: material, stocks: stocks)
    }
}

/// Two-dimensional sheet nesting with guillotine-friendly shelves.
public enum SheetNesting {
    public struct Placement: Sendable, Equatable {
        public var partName: String
        public var x: Double
        public var y: Double
        public var width: Double
        public var height: Double
    }
    public struct Sheet: Sendable, Equatable {
        public var width: Double
        public var height: Double
        public var placements: [Placement]
        public var usedArea: Double { placements.reduce(0) { $0 + $1.width * $1.height } }
        public var utilisation: Double { usedArea / (width * height) }
    }
    public struct Result: Sendable, Equatable {
        public var material: String
        public var sheets: [Sheet]
        public var utilisation: Double {
            let total = sheets.reduce(0.0) { $0 + $1.width * $1.height }
            return total > 0 ? sheets.reduce(0.0) { $0 + $1.usedArea } / total : 0
        }
    }

    /// Shelf (next-fit decreasing height) packing: parts sorted by height form rows;
    /// each row is a full-width guillotine cut, each part a cross cut. Rotation allowed.
    public static func nest(_ parts: [Part], material: String, sheetWidth: Double = 1200, sheetHeight: Double = 2400, kerf: Double = 4,
                            allowRotation: Bool = true) -> Result {
        struct Piece { var name: String; var w: Double; var h: Double }
        var pieces: [Piece] = []
        for p in parts where p.material == material {
            for _ in 0..<p.quantity {
                var w = p.width, h = p.length
                if allowRotation, w > h { swap(&w, &h) }
                if allowRotation, h > sheetHeight, w <= sheetHeight, h <= sheetWidth { swap(&w, &h) }
                pieces.append(Piece(name: p.name, w: w, h: h))
            }
        }
        pieces.sort { $0.h > $1.h || ($0.h == $1.h && $0.w > $1.w) }
        var sheets: [Sheet] = []
        var shelfY = 0.0, shelfH = 0.0, cursorX = 0.0
        func newSheet() {
            sheets.append(Sheet(width: sheetWidth, height: sheetHeight, placements: []))
            shelfY = 0; shelfH = 0; cursorX = 0
        }
        newSheet()
        for piece in pieces {
            guard piece.w <= sheetWidth && piece.h <= sheetHeight else { continue }
            if cursorX + piece.w > sheetWidth {
                shelfY += shelfH + kerf
                shelfH = 0
                cursorX = 0
            }
            if shelfY + piece.h > sheetHeight {
                newSheet()
            }
            sheets[sheets.count - 1].placements.append(Placement(partName: piece.name, x: cursorX, y: shelfY, width: piece.w, height: piece.h))
            cursorX += piece.w + kerf
            shelfH = max(shelfH, piece.h)
        }
        return Result(material: material, sheets: sheets.filter { !$0.placements.isEmpty })
    }
}
