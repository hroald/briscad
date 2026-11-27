import BriscadCore
import BriscadGeometry
import Foundation

/// Vector drawing primitives in paper millimetres, origin bottom-left.
public enum DrawingItem: Sendable, Equatable {
    public enum Align: Sendable, Equatable { case left, center, right }
    case line(Vec2, Vec2, width: Double, dashed: Bool)
    case polyline([Vec2], width: Double, closed: Bool, dashed: Bool = false)
    case polygon(Polygon2, fill: Double, stroke: Double)   // fill: gray level 0…1 (1 = white), stroke width
    case arc(center: Vec2, radius: Double, start: Double, end: Double, width: Double)
    case text(String, at: Vec2, size: Double, angle: Double, align: Align)
}

public struct DrawingPage: Sendable, Equatable {
    public var width: Double
    public var height: Double
    public var title: String
    public var items: [DrawingItem]

    public init(width: Double, height: Double, title: String, items: [DrawingItem] = []) {
        self.width = width
        self.height = height
        self.title = title
        self.items = items
    }

    public static let a3Landscape = (width: 420.0, height: 297.0)
    public static let a4Landscape = (width: 297.0, height: 210.0)
}
